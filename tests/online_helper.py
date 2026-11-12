#!/usr/bin/env python3
"""DEAD AIR: 03:17 - end-to-end test of the ONLINE flow (no UI).

Starts the real lobby backend (uvicorn, local allocator, temporary SQLite DB),
talks to its HTTP API exactly like the game client does, lets the backend spawn
real ticket-authenticated Godot dedicated servers and connects real headless
bot clients to them.

    python tests/online_helper.py                # both scenarios
    python tests/online_helper.py flow           # private lobby / tickets / reconnect / cleanup
    python tests/online_helper.py matchmaking    # public matchmaking
    python tests/run_tests.py online             # same, through the normal runner

Every step prints "  PASS|FAIL  <step>  <detail>". Logs: tests/logs/online_<case>/
(backend.log, servers/<session_id>.log, bot_<name>.log).
"""
from __future__ import annotations

import base64
import glob
import hashlib
import hmac
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOGS = ROOT / "tests" / "logs"
BACKEND_DIR = ROOT / "backend"
TICKET_SECRET = "online-test-ticket-secret-0317-not-for-production"
SERVER_KEY = "online-test-server-key-0317-not-for-production"
# Inside the documented game port range (24500-24599) but away from its start so a
# developer's own backend on the default range is not disturbed.
PORT_MIN, PORT_MAX = 24560, 24589


def find_godot() -> str:
    env = os.environ.get("GODOT_BIN")
    if env:
        return env
    for pat in ("tools/godot/*console.exe", "tools/godot/Godot*linux*", "tools/godot/Godot*"):
        hits = sorted(glob.glob(str(ROOT / pat)))
        if hits:
            return hits[0]
    return shutil.which("godot") or "godot"


def backend_python() -> str:
    for rel in (".venv/Scripts/python.exe", ".venv/bin/python"):
        p = BACKEND_DIR / rel
        if p.exists():
            return str(p)
    raise RuntimeError("backend/.venv not found - run backend/run_dev.ps1 (or run_dev.sh) once to create it")


def free_tcp_port() -> int:
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def udp_port_free(port: int) -> bool:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.bind(("0.0.0.0", port))
        return True
    except OSError:
        return False
    finally:
        s.close()


def game_servers_running(marker: str) -> int:
    """Number of game-server processes whose command line contains `marker` (a session
    id or the test backend's URL). Port probing is not used for this: on Windows a
    second UDP socket can bind 0.0.0.0:<port> while Godot listens on the dual-stack
    wildcard, so a "free" probe proves nothing."""
    try:
        if os.name == "nt":
            ps = ("@(Get-CimInstance Win32_Process | Where-Object { $_.Name -like 'Godot*' -and $_.CommandLine -like '*--server*' -and "
                  "$_.CommandLine -like '*%s*' }).Count" % marker.replace("'", "''"))
            out = subprocess.run(["powershell", "-NoProfile", "-Command", ps], capture_output=True, text=True, timeout=40).stdout
            return int(out.strip() or 0)
        out = subprocess.run(["pgrep", "-f", "--", "[Gg]odot.*--server.*" + marker], capture_output=True, text=True, timeout=20).stdout
        return len(out.split())
    except (OSError, ValueError, subprocess.SubprocessError):
        return -1


def make_ticket(sid: str, pid: str, name: str, exp: int, owner: bool, secret: str = TICKET_SECRET) -> str:
    """Same format as backend/app/tickets.py (docs/BACKEND.md) - used to craft bad tickets."""
    payload = json.dumps({"sid": sid, "pid": pid, "name": name, "exp": exp, "owner": owner},
                         separators=(",", ":"), ensure_ascii=False).encode()
    b64 = base64.urlsafe_b64encode(payload).decode().rstrip("=")
    sig = hmac.new(secret.encode(), b64.encode("ascii"), hashlib.sha256).hexdigest()
    return f"{b64}.{sig}"


class Steps:
    def __init__(self) -> None:
        self.lines: list[str] = []
        self.ok = True

    def step(self, name: str, ok: bool, detail: str = "") -> bool:
        line = f"    {'PASS' if ok else 'FAIL'}  {name}" + (f"  - {detail}" if detail else "")
        self.lines.append(line)
        print(line, flush=True)
        if not ok:
            self.ok = False
        return ok


class Backend:
    """The real backend process, configured for local multi-client testing."""

    def __init__(self, log_dir: Path) -> None:
        self.log_dir = log_dir
        self.port = free_tcp_port()
        self.url = f"http://127.0.0.1:{self.port}"
        self.proc: subprocess.Popen | None = None
        self.server_logs = log_dir / "servers"

    def start(self) -> None:
        godot = find_godot()
        env = dict(os.environ)
        db = (self.log_dir / "online_test.db").as_posix()
        env.update({
            "DEADAIR_ENV": "development",
            "DEADAIR_ENV_FILE": str(self.log_dir / "no.env"),     # ignore a developer's backend/.env
            "DEADAIR_ALLOCATOR": "local",
            "DEADAIR_GODOT_BIN": godot,
            "DEADAIR_PROJECT_PATH": str(ROOT),
            "DEADAIR_BACKEND_URL": self.url,
            "DEADAIR_PUBLIC_HOST": "127.0.0.1",
            "DEADAIR_TICKET_SECRET": TICKET_SECRET,
            "DEADAIR_SERVER_API_KEY": SERVER_KEY,
            "DEADAIR_PORT_MIN": str(PORT_MIN),
            "DEADAIR_PORT_MAX": str(PORT_MAX),
            "DEADAIR_RATE_STRICT": "1000",
            "DEADAIR_RATE_GENERAL": "5000",
            "DEADAIR_LOG_DIR": str(self.server_logs),
            "DATABASE_URL": f"sqlite:///{db}",
            # The default launch contract plus short test timings for the game server.
            "DEADAIR_SERVER_CMD": ('"{godot}" --headless --path "{project}" -- --server --port={port} '
                                   "--session={session_id} --backend={backend_url} "
                                   "--countdown=1 --reconnect-window=30 --empty-timeout=20"),
            "PYTHONUNBUFFERED": "1",
        })
        kwargs: dict = {}
        if os.name == "nt":
            kwargs["creationflags"] = subprocess.CREATE_NEW_PROCESS_GROUP
        self._log = open(self.log_dir / "backend.log", "w")
        self.proc = subprocess.Popen(
            [backend_python(), "-m", "uvicorn", "app.main:app", "--host", "127.0.0.1", "--port", str(self.port)],
            cwd=str(BACKEND_DIR), env=env, stdout=self._log, stderr=subprocess.STDOUT, **kwargs)
        deadline = time.time() + 30
        while time.time() < deadline:
            if self.proc.poll() is not None:
                raise RuntimeError("backend exited during start - see backend.log")
            try:
                st, body = self.call("GET", "/health")
                if st == 200:
                    return
            except OSError:
                pass
            time.sleep(0.3)
        raise RuntimeError("backend did not answer /health within 30 s")

    def call(self, method: str, path: str, token: str = "", body: dict | None = None) -> tuple[int, dict]:
        data = json.dumps(body).encode() if body is not None else (b"" if method == "POST" else None)
        req = urllib.request.Request(self.url + path, data=data, method=method)
        req.add_header("Content-Type", "application/json")
        if token:
            req.add_header("Authorization", "Bearer " + token)
        try:
            with urllib.request.urlopen(req, timeout=40) as r:
                raw = r.read()
                return r.status, (json.loads(raw) if raw else {})
        except urllib.error.HTTPError as e:
            raw = e.read()
            try:
                return e.code, json.loads(raw) if raw else {}
            except ValueError:
                return e.code, {"detail": raw.decode(errors="replace")}

    def stop(self) -> None:
        if self.proc is None:
            return
        if self.proc.poll() is None:
            try:
                # Graceful first so the allocator stops the game servers it started.
                if os.name == "nt":
                    self.proc.send_signal(signal.CTRL_BREAK_EVENT)
                else:
                    self.proc.terminate()
                self.proc.wait(timeout=12)
            except (subprocess.TimeoutExpired, OSError):
                pass
        if self.proc.poll() is None:
            if os.name == "nt":
                subprocess.run(["taskkill", "/PID", str(self.proc.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
            else:
                self.proc.kill()
            try:
                self.proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                pass
        self._log.close()


class Bots:
    def __init__(self, log_dir: Path) -> None:
        self.log_dir = log_dir
        self.godot = find_godot()
        self.procs: dict[str, tuple[subprocess.Popen, object]] = {}

    def launch(self, name: str, port: int, **flags) -> None:
        cmd = [self.godot, "--headless", "--path", str(ROOT), "--", "--bot=online_join",
               f"--port={port}", f"--name={name}", "--timeout=200"]
        cmd += [f"--{k.replace('_', '-')}={v}" for k, v in flags.items()]
        out = open(self.log_dir / f"bot_{name}.log", "w")
        self.procs[name] = (subprocess.Popen(cmd, stdout=out, stderr=subprocess.STDOUT), out)

    def text(self, name: str) -> str:
        p = self.log_dir / f"bot_{name}.log"
        return p.read_text(errors="replace") if p.exists() else ""

    def wait_line(self, name: str, needle: str, timeout: float = 60) -> str:
        """Returns the first log line containing `needle` ('' on timeout / bot exit without it)."""
        deadline = time.time() + timeout
        while time.time() < deadline:
            for line in self.text(name).splitlines():
                if needle in line:
                    return line
            if self.procs[name][0].poll() is not None:
                time.sleep(0.3)
                for line in self.text(name).splitlines():
                    if needle in line:
                        return line
                return ""
            time.sleep(0.25)
        return ""

    def result(self, name: str, timeout: float = 60) -> tuple[bool, str]:
        proc, out = self.procs[name]
        try:
            proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        out.close()
        text = self.text(name)
        errors = [l for l in text.splitlines() if "SCRIPT ERROR" in l or "Parse Error" in l]
        res = [l for l in text.splitlines() if l.startswith("BOT_RESULT")]
        if errors:
            return False, "script error: " + errors[0][:160]
        if not res:
            return False, "NO RESULT (crashed or timed out)"
        return " PASS " in res[-1] + " ", res[-1]

    def kill_all(self) -> None:
        for proc, out in self.procs.values():
            if proc.poll() is None:
                proc.kill()
            try:
                out.close()
            except Exception:
                pass


def _slot_of(line: str) -> int:
    for part in line.split():
        if part.startswith("slot="):
            return int(part[5:])
    return -1


def _guest(be: Backend, name: str) -> dict:
    st, body = be.call("POST", "/v1/auth/guest", body={"display_name": name})
    if st != 200:
        raise RuntimeError(f"guest auth for {name} failed: {st} {body}")
    body["name"] = name
    return body


def _prepare(case: str) -> Path:
    log_dir = LOGS / f"online_{case}"
    shutil.rmtree(log_dir, ignore_errors=True)
    log_dir.mkdir(parents=True, exist_ok=True)
    return log_dir


# ------------------------------------------------------------------------------------------
def run_flow() -> tuple[bool, list[str]]:
    """Private lobby -> 4 ticketed clients -> rejections -> in_game -> reconnect -> cleanup."""
    s = Steps()
    log_dir = _prepare("flow")
    be = Backend(log_dir)
    bots = Bots(log_dir)
    stop_file = log_dir / "stop.flag"
    drop_file = log_dir / "drop.flag"
    try:
        be.start()
        s.step("backend started", True, f"{be.url}, allocator=local, game ports {PORT_MIN}-{PORT_MAX}")

        # --- HTTP API, exactly what BackendClient does ---
        players = [_guest(be, f"Online{i}") for i in range(1, 6)]
        s.step("guest auth x5", len({p["player_id"] for p in players}) == 5 and all(p["token"] for p in players),
               "5 distinct player ids")
        p1, p2, p3, p4, p5 = players
        st, lobby = be.call("POST", "/v1/lobbies", p1["token"], {"public": False, "region": "local"})
        ok = st == 200 and len(lobby.get("code", "")) == 6 and lobby.get("ticket") and lobby.get("port") and lobby.get("is_owner") is True
        if not s.step("create private lobby", bool(ok), f"HTTP {st} code={lobby.get('code')} host={lobby.get('host')} port={lobby.get('port')} owner={lobby.get('is_owner')}"):
            if st == 503:
                s.step("hint", False, "backend could not start the Godot server - see backend.log")
            return s.ok, s.lines
        code, sid, port = lobby["code"], lobby["session_id"], int(lobby["port"])
        joins = {p1["player_id"]: lobby}
        all_ok = True
        for p in (p2, p3, p4):
            st, j = be.call("POST", f"/v1/lobbies/{code.lower()}/join", p["token"])
            all_ok = all_ok and st == 200 and j.get("session_id") == sid and int(j.get("port", 0)) == port and j.get("is_owner") is False
            joins[p["player_id"]] = j
        s.step("3 more players join by code (lower-case accepted)", all_ok, f"same session {sid[:8]}.. port {port}")
        st, body = be.call("POST", f"/v1/lobbies/{code}/join", p5["token"])
        s.step("5th player gets 409 (lobby full)", st == 409, f"HTTP {st} {body.get('detail', '')}")
        st, body = be.call("POST", "/v1/lobbies/ZZZZ99/join", p5["token"])
        s.step("invalid code gets 404", st == 404, f"HTTP {st} {body.get('detail', '')}")
        st, info = be.call("GET", f"/v1/lobbies/{code}", p1["token"])
        s.step("lobby info: state lobby, 4/4", st == 200 and info.get("state") == "lobby" and info.get("player_count") == 4,
               f"HTTP {st} state={info.get('state')} players={info.get('player_count')}/{info.get('max_players')}")

        # --- the backend really spawned a Godot dedicated server with ticket auth ---
        srv_log = be.server_logs / f"{sid}.log"
        deadline = time.time() + 30
        text = ""
        while time.time() < deadline:
            text = srv_log.read_text(errors="replace") if srv_log.exists() else ""
            if "dedicated server listening" in text:
                break
            time.sleep(0.5)
        listening = [l for l in text.splitlines() if "dedicated server listening" in l]
        s.step("backend spawned a real Godot dedicated server (ticket auth ON)",
               bool(listening) and "auth tickets" in listening[0] and game_servers_running(sid) > 0,
               (listening[0].strip() if listening else f"no 'listening' line in {srv_log.name}: {text[-200:]!r}"))

        # --- bad tickets are refused with the right reason ---
        good = joins[p1["player_id"]]["ticket"]
        b64, sig = good.split(".")
        forged = b64 + "." + ("0" if sig[0] != "0" else "1") + sig[1:]
        expired = make_ticket(sid, p5["player_id"], "Expired", int(time.time()) - 120, False)
        st, other = be.call("POST", "/v1/lobbies", p5["token"], {"public": False})
        other_ok = st == 200 and other.get("session_id") != sid
        wrong_secret = make_ticket(sid, p5["player_id"], "Intruder", int(time.time()) + 60, True, "some-other-secret")
        bots.launch("XForged", port, ticket=forged, expect_reject="bad_ticket_signature")
        bots.launch("XExpired", port, ticket=expired, expect_reject="ticket_expired")
        bots.launch("XWrongKey", port, ticket=wrong_secret, expect_reject="bad_ticket_signature")
        bots.launch("XNoTicket", port, expect_reject="malformed_ticket")
        if other_ok:
            bots.launch("XOther", port, ticket=other["ticket"], expect_reject="another_session")
        for name, what in (("XForged", "forged signature"), ("XExpired", "expired ticket"),
                           ("XWrongKey", "ticket signed with another secret"), ("XNoTicket", "no ticket at all")):
            ok, line = bots.result(name, 60)
            s.step(f"rejected: {what}", ok, line)
        if other_ok:
            ok, line = bots.result("XOther", 60)
            s.step("rejected: valid ticket of another session", ok, line)
            be.call("POST", f"/v1/lobbies/{other['code']}/leave", p5["token"])
        else:
            s.step("rejected: valid ticket of another session", False, f"could not create a second session: HTTP {st}")

        # --- 4 real clients with fresh tickets (members may always join again) ---
        fresh = {}
        for p in (p1, p2, p3, p4):
            st, j = be.call("POST", f"/v1/lobbies/{code}/join", p["token"])
            fresh[p["player_id"]] = j.get("ticket", "")
        s.step("members re-request tickets while in the lobby", all(fresh.values()), "4 fresh tickets")
        for i, p in enumerate((p1, p2, p3, p4), start=1):
            flags = {"ticket": fresh[p["player_id"]], "expect": 4, "hold": 150}
            if i == 4:
                flags["drop_file"] = str(drop_file)
            else:
                flags["stop_file"] = str(stop_file)
            bots.launch(f"B{i}", port, **flags)
        slots = {}
        in_match = True
        for i in range(1, 5):
            line = bots.wait_line(f"B{i}", "IN_MATCH", 90)
            in_match = in_match and line != ""
            slots[i] = _slot_of(line) if line else -1
        s.step("4 ticketed bots joined and entered the match (4 players in snapshots)",
               in_match and sorted(slots.values()) == [0, 1, 2, 3], f"slots {slots}")
        if not in_match:
            for i in range(1, 5):
                tail = bots.text(f"B{i}").strip().splitlines()[-1:] or ["(empty log)"]
                s.step(f"  B{i} log tail", False, tail[0][:200])
            return s.ok, s.lines

        # --- heartbeat moves the backend session to in_game; lobby is closed to others ---
        state = ""
        deadline = time.time() + 25
        while time.time() < deadline:
            st, info = be.call("GET", f"/v1/lobbies/{code}", p1["token"])
            state = info.get("state", "")
            if state == "in_game":
                break
            time.sleep(1.0)
        s.step("backend lobby state turns in_game (server heartbeat)", state == "in_game", f"state={state}")
        st, body = be.call("POST", f"/v1/lobbies/{code}/join", p5["token"])
        s.step("non-member join during the match gets 403", st == 403, f"HTTP {st} {body.get('detail', '')}")

        # --- reconnect: B4 drops without leaving, asks for a new ticket, gets its slot back ---
        drop_file.write_text("drop")
        ok, line = bots.result("B4", 30)
        s.step("B4 dropped its connection without leaving", ok, line)
        st, again = be.call("POST", f"/v1/lobbies/{code}/join", p4["token"])
        s.step("member re-join during the match returns a fresh ticket",
               st == 200 and again.get("ticket") and again.get("ticket") != fresh[p4["player_id"]]
               and again.get("session_id") == sid and int(again.get("port", 0)) == port,
               f"HTTP {st} same session/port, new ticket={again.get('ticket') != fresh[p4['player_id']]}")
        if st == 200:
            bots.launch("R4", port, ticket=again["ticket"], expect=4, reconnect=1, expect_slot=slots[4],
                        stop_file=str(stop_file), hold=150)
            wline = bots.wait_line("R4", "WELCOME", 60)
            mline = bots.wait_line("R4", "IN_MATCH", 60)
            s.step("reconnecting bot gets its old slot back (welcome.reconnect == true)",
                   "reconnect=true" in wline and _slot_of(wline) == slots[4] and mline != "",
                   (wline.strip() or "no WELCOME line") + (" | " + mline.strip() if mline else " | never re-entered the match"))

        # --- everybody leaves; the server stops by itself; the backend ends the session ---
        stop_file.write_text("stop")
        names = ["B1", "B2", "B3"] + (["R4"] if "R4" in bots.procs else [])
        all_pass = True
        for name in names:
            ok, line = bots.result(name, 60)
            all_pass = all_pass and ok
            s.step(f"bot {name} result", ok, line)
        state = ""
        t0 = time.time()
        deadline = t0 + 120
        while time.time() < deadline:
            st, info = be.call("GET", f"/v1/lobbies/{code}", p1["token"])
            state = info.get("state", "")
            if state == "ended":
                break
            time.sleep(1.0)
        s.step("backend marks the session ended after everyone left", state == "ended",
               f"state={state} after {time.time() - t0:.0f} s")
        st, body = be.call("POST", f"/v1/lobbies/{code}/join", p1["token"])
        s.step("joining the ended session gets 410", st == 410, f"HTTP {st} {body.get('detail', '')}")
        running = 1
        deadline = time.time() + 30
        while time.time() < deadline:
            running = game_servers_running(sid)
            if running == 0:
                break
            time.sleep(1.0)
        text = srv_log.read_text(errors="replace") if srv_log.exists() else ""
        blog = (log_dir / "backend.log").read_text(errors="replace")
        ending = [l.strip() for l in text.splitlines() if "session ending" in l]
        s.step("server ended the session itself and its process is gone",
               running == 0 and bool(ending),
               f"processes for this session: {running}; {ending[0] if ending else 'no session-ending line in the server log'}")
        s.step("backend released the session (port back in the pool)", f"session {sid}: game server stopped" in blog,
               "backend.log: 'game server stopped'" if f"session {sid}: game server stopped" in blog else "no 'game server stopped' line in backend.log")
        errs = [l for l in text.splitlines() if "SCRIPT ERROR" in l or "Parse Error" in l]
        s.step("no script errors in the dedicated server log", not errs, errs[0][:160] if errs else srv_log.name)
    except Exception as exc:   # noqa: BLE001 - report anything as a failed step
        s.step("unexpected error", False, f"{type(exc).__name__}: {exc}")
    finally:
        bots.kill_all()
        be.stop()
        left = game_servers_running(f"--backend={be.url}")
        s.step("backend stopped; no game server left running", left == 0, f"{left} game-server process(es) of this backend still running")
    return s.ok, s.lines


def run_matchmaking() -> tuple[bool, list[str]]:
    """Two 'find match' callers land in the same public session; private lobbies are never matched."""
    s = Steps()
    log_dir = _prepare("matchmaking")
    be = Backend(log_dir)
    bots = Bots(log_dir)
    stop_file = log_dir / "stop.flag"
    try:
        be.start()
        s.step("backend started", True, be.url)
        m1, m2, m3, m4 = (_guest(be, f"Match{i}") for i in range(1, 5))
        st, priv = be.call("POST", "/v1/lobbies", m3["token"], {"public": False})
        s.step("a private lobby exists first", st == 200, f"HTTP {st} code={priv.get('code')}")
        st1, a = be.call("POST", "/v1/matchmaking/find", m1["token"], {"region": "local"})
        s.step("find match #1 creates a public session", st1 == 200 and a.get("is_owner") is True and a.get("code") != priv.get("code"),
               f"HTTP {st1} code={a.get('code')} port={a.get('port')} owner={a.get('is_owner')}")
        st2, b = be.call("POST", "/v1/matchmaking/find", m2["token"], {"region": "local"})
        same = st2 == 200 and b.get("session_id") == a.get("session_id") and b.get("port") == a.get("port") and b.get("code") == a.get("code")
        s.step("find match #2 lands in the same public session", same,
               f"HTTP {st2} code={b.get('code')} port={b.get('port')} owner={b.get('is_owner')}")
        st, c = be.call("POST", "/v1/matchmaking/find", m4["token"], {"region": "local"})
        s.step("find match #3 joins it too, never the private lobby", st == 200 and c.get("code") == a.get("code"),
               f"HTTP {st} code={c.get('code')}")
        st, info = be.call("GET", f"/v1/lobbies/{a.get('code')}", m1["token"])
        s.step("lobby info: public, 3 players", st == 200 and info.get("public") is True and info.get("player_count") == 3,
               f"public={info.get('public')} players={info.get('player_count')}")
        if same:
            port = int(a["port"])
            bots.launch("M1", port, ticket=a["ticket"], expect=2, lobby_only=1, stop_file=str(stop_file), hold=90)
            bots.launch("M2", port, ticket=b["ticket"], expect=2, lobby_only=1, stop_file=str(stop_file), hold=90)
            l1 = bots.wait_line("M1", "WELCOME", 60)
            l2 = bots.wait_line("M2", "WELCOME", 60)
            time.sleep(3.0)
            stop_file.write_text("stop")
            r1 = bots.result("M1", 60)
            r2 = bots.result("M2", 60)
            s.step("both matched players meet in the same server lobby", r1[0] and r2[0] and l1 != "" and l2 != "",
                   f"{r1[1]} | {r2[1]}")
    except Exception as exc:   # noqa: BLE001
        s.step("unexpected error", False, f"{type(exc).__name__}: {exc}")
    finally:
        bots.kill_all()
        be.stop()
        left = game_servers_running(f"--backend={be.url}")
        s.step("backend stopped; no game server left running", left == 0, f"{left} game-server process(es) of this backend still running")
    return s.ok, s.lines


SCENARIOS = {"flow": run_flow, "matchmaking": run_matchmaking}


def main() -> int:
    want = [a for a in sys.argv[1:] if not a.startswith("--")]
    failed = []
    for name, fn in SCENARIOS.items():
        if want and not any(w in name for w in want):
            continue
        print(f"online_{name}:", flush=True)
        t = time.time()
        ok, _ = fn()
        print(f"[{'PASS' if ok else 'FAIL'}] online_{name}  ({time.time() - t:.1f}s)\n", flush=True)
        if not ok:
            failed.append(name)
    print("online: all passed" if not failed else f"online: FAILED: {', '.join(failed)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
