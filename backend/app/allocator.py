"""Session allocation: where does the game server for a session run?

    Allocator.allocate(session) -> (host, port)   start / reserve a game server
    Allocator.release(session)                    stop it and free the slot
    Allocator.is_alive(session) -> bool           is it still there?

`session` is anything with an `.id` attribute (the ORM GameSession works).

Implementations:
  LocalProcessAllocator  spawns one game-server process per session on THIS host
  StaticAllocator        hands out pre-configured host:port pairs (external fleet)
  FakeAllocator          no processes at all (tests / API smoke runs)

Adding more hosts later: implement another Allocator (e.g. one that calls a
small agent on each game host, or a cloud fleet API) and register it in
`build_allocator`. The rest of the backend only talks to this interface; the
chosen host is stored per session in the database. See docs/SERVER_ADMIN.md.
"""
from __future__ import annotations

import atexit
import logging
import os
import shlex
import signal
import socket
import subprocess
import threading
from abc import ABC, abstractmethod
from pathlib import Path
from typing import IO, Any, Optional

from .settings import Settings

log = logging.getLogger("deadair.allocator")


class AllocationError(RuntimeError):
    """No capacity, or the game server could not be started."""


class Allocator(ABC):
    #: True if a session whose server never sends a heartbeat must be reaped.
    expects_heartbeat: bool = True

    @abstractmethod
    def allocate(self, session: Any) -> tuple[str, int]: ...

    @abstractmethod
    def release(self, session: Any) -> None: ...

    @abstractmethod
    def is_alive(self, session: Any) -> bool: ...

    def adopt(self, session_id: str, host: str, port: int) -> None:
        """Re-register a session that was allocated before a backend restart."""

    def shutdown(self) -> list[str]:
        """Stop everything this allocator started. Returns the affected session ids."""
        return []


class PortPool:
    """Thread-safe pool of UDP ports keyed by session id."""

    def __init__(self, port_min: int, port_max: int) -> None:
        self._ports = list(range(port_min, port_max + 1))
        self._by_session: dict[str, int] = {}
        self._lock = threading.Lock()
        self._next = 0

    def acquire(self, session_id: str, probe: bool = False) -> int:
        with self._lock:
            if session_id in self._by_session:
                return self._by_session[session_id]
            used = set(self._by_session.values())
            n = len(self._ports)
            for i in range(n):
                port = self._ports[(self._next + i) % n]
                if port in used:
                    continue
                if probe and not _udp_port_free(port):
                    continue
                self._by_session[session_id] = port
                # rotate so a just-released port is not reused immediately
                self._next = (self._next + i + 1) % n
                return port
        raise AllocationError("no free game port")

    def reserve(self, session_id: str, port: int) -> None:
        with self._lock:
            self._by_session[session_id] = port

    def release(self, session_id: str) -> Optional[int]:
        with self._lock:
            return self._by_session.pop(session_id, None)

    def port_of(self, session_id: str) -> Optional[int]:
        with self._lock:
            return self._by_session.get(session_id)

    def in_use(self) -> dict[str, int]:
        with self._lock:
            return dict(self._by_session)


def _udp_port_free(port: int) -> bool:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind(("0.0.0.0", port))
        return True
    except OSError:
        return False
    finally:
        sock.close()


class FakeAllocator(Allocator):
    """Reserves ports but starts nothing. For tests and API smoke runs."""

    expects_heartbeat = False

    def __init__(self, settings: Settings) -> None:
        self.host = settings.public_host
        self.pool = PortPool(settings.port_min, settings.port_max)
        self.dead: set[str] = set()
        self.released: list[str] = []

    def allocate(self, session: Any) -> tuple[str, int]:
        return self.host, self.pool.acquire(session.id)

    def release(self, session: Any) -> None:
        self.pool.release(session.id)
        self.released.append(session.id)

    def is_alive(self, session: Any) -> bool:
        return session.id not in self.dead and self.pool.port_of(session.id) is not None

    def adopt(self, session_id: str, host: str, port: int) -> None:
        self.pool.reserve(session_id, port)

    def kill(self, session_id: str) -> None:
        """Test helper: simulate the server process dying."""
        self.dead.add(session_id)


class StaticAllocator(Allocator):
    """Hands out entries of DEADAIR_STATIC_SERVERS. Nothing is spawned; the fleet
    is managed externally and each server must heartbeat like any other."""

    def __init__(self, settings: Settings) -> None:
        self._servers = list(settings.static_servers)
        self._by_session: dict[str, tuple[str, int]] = {}
        self._lock = threading.Lock()

    def allocate(self, session: Any) -> tuple[str, int]:
        with self._lock:
            if session.id in self._by_session:
                return self._by_session[session.id]
            used = set(self._by_session.values())
            for server in self._servers:
                if server not in used:
                    self._by_session[session.id] = server
                    return server
        raise AllocationError("no free static game server")

    def release(self, session: Any) -> None:
        with self._lock:
            self._by_session.pop(session.id, None)

    def is_alive(self, session: Any) -> bool:
        with self._lock:
            return session.id in self._by_session

    def adopt(self, session_id: str, host: str, port: int) -> None:
        with self._lock:
            self._by_session[session_id] = (host, port)


class LocalProcessAllocator(Allocator):
    """Spawns one game-server process per session on the local machine."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.pool = PortPool(settings.port_min, settings.port_max)
        self.log_dir = Path(settings.log_dir)
        self._procs: dict[str, subprocess.Popen] = {}
        self._logs: dict[str, IO[bytes]] = {}
        self._adopted: set[str] = set()
        self._lock = threading.Lock()
        atexit.register(self.shutdown)

    # -- interface ---------------------------------------------------------
    def allocate(self, session: Any) -> tuple[str, int]:
        sid = session.id
        port = self.pool.acquire(sid, probe=True)
        try:
            self._spawn(sid, port, str(getattr(session, "code", "") or ""))
        except Exception as exc:
            self.pool.release(sid)
            log.error("failed to start game server for session %s: %s", sid, type(exc).__name__)
            raise AllocationError("could not start game server") from exc
        return self.settings.public_host, port

    def release(self, session: Any) -> None:
        self._stop(session.id)

    def is_alive(self, session: Any) -> bool:
        with self._lock:
            proc = self._procs.get(session.id)
            if proc is None:
                # adopted after a backend restart: no handle, heartbeats decide
                return session.id in self._adopted
        return proc.poll() is None

    def adopt(self, session_id: str, host: str, port: int) -> None:
        self.pool.reserve(session_id, port)
        with self._lock:
            self._adopted.add(session_id)

    def shutdown(self) -> list[str]:
        with self._lock:
            sids = list(self._procs)
        for sid in sids:
            self._stop(sid)
        return sids

    # -- internals ---------------------------------------------------------
    def build_command(self, session_id: str, port: int) -> str:
        s = self.settings
        return s.server_cmd.format(
            godot=s.godot_bin,
            project=s.project_path,
            port=port,
            session_id=session_id,
            backend_url=s.backend_url,
        )

    def _spawn(self, sid: str, port: int, code: str = "") -> None:
        cmd = self.build_command(sid, port)
        self.log_dir.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ)
        # secrets go through the environment, never the command line or logs
        env["DEADAIR_TICKET_SECRET"] = self.settings.ticket_secret
        env["DEADAIR_SERVER_API_KEY"] = self.settings.server_api_key
        env["DEADAIR_SESSION_ID"] = sid
        env["DEADAIR_INVITE_CODE"] = code   # shown in the in-game lobby
        logfile = open(self.log_dir / f"{sid}.log", "ab")
        kwargs: dict[str, Any] = dict(
            stdin=subprocess.DEVNULL, stdout=logfile, stderr=subprocess.STDOUT, env=env
        )
        try:
            if os.name == "nt":
                # CreateProcess takes the command line as one string
                kwargs["creationflags"] = subprocess.CREATE_NEW_PROCESS_GROUP
                proc = subprocess.Popen(cmd, **kwargs)
            else:
                kwargs["start_new_session"] = True
                proc = subprocess.Popen(shlex.split(cmd), **kwargs)
        except Exception:
            logfile.close()
            raise
        with self._lock:
            self._procs[sid] = proc
            self._logs[sid] = logfile
        log.info("session %s: game server pid %s on udp port %s", sid, proc.pid, port)

    def _stop(self, sid: str) -> None:
        with self._lock:
            proc = self._procs.pop(sid, None)
            logfile = self._logs.pop(sid, None)
            self._adopted.discard(sid)
        if proc is not None:
            _terminate_tree(proc)
            log.info("session %s: game server stopped", sid)
        if logfile is not None:
            try:
                logfile.close()
            except OSError:
                pass
        self.pool.release(sid)


def _terminate_tree(proc: subprocess.Popen, grace: float = 5.0) -> None:
    """Terminate a process and its children (the Godot console wrapper on Windows
    starts the real engine as a child). Works on Windows and POSIX."""
    if proc.poll() is not None:
        return
    try:
        if os.name == "nt":
            subprocess.run(
                ["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=10,
                check=False,
            )
        else:
            os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
        proc.wait(timeout=grace)
        return
    except (OSError, subprocess.SubprocessError):
        pass
    try:
        if os.name != "nt":
            try:
                os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
            except OSError:
                pass
        proc.kill()
        proc.wait(timeout=grace)
    except (OSError, subprocess.SubprocessError):
        log.warning("could not confirm termination of pid %s", proc.pid)


def build_allocator(settings: Settings) -> Allocator:
    if settings.allocator == "local":
        return LocalProcessAllocator(settings)
    if settings.allocator == "static":
        return StaticAllocator(settings)
    if settings.allocator == "fake":
        return FakeAllocator(settings)
    raise ValueError(f"unknown allocator {settings.allocator!r}")
