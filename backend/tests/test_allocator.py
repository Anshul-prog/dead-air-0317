from __future__ import annotations

import sys
import time
from pathlib import Path
from types import SimpleNamespace

import pytest

from app.allocator import (
    AllocationError,
    FakeAllocator,
    LocalProcessAllocator,
    PortPool,
    StaticAllocator,
    build_allocator,
)
from app.settings import DEFAULT_SERVER_CMD, load_settings

from conftest import SERVER_HEADERS, TEST_SECRET, TEST_SERVER_KEY, Guest, make_env

FAKE_SERVER = Path(__file__).parent / "fake_game_server.py"
LOCAL_CMD = (
    '"{godot}" "{project}/fake_game_server.py" --server --port={port} '
    "--session={session_id} --backend={backend_url}"
)


def sess(sid: str):
    return SimpleNamespace(id=sid)


def local_env(tmp_path, **overrides):
    values = dict(
        DEADAIR_ALLOCATOR="local",
        DEADAIR_SERVER_CMD=LOCAL_CMD,
        DEADAIR_GODOT_BIN=sys.executable,
        DEADAIR_PROJECT_PATH=FAKE_SERVER.parent.as_posix(),
        DEADAIR_PORT_MIN=24890,
        DEADAIR_PORT_MAX=24899,
    )
    values.update(overrides)
    return make_env(tmp_path, **values)


def wait_for(predicate, timeout=10.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if predicate():
            return True
        time.sleep(0.05)
    return False


def test_port_pool():
    pool = PortPool(100, 102)
    assert [pool.acquire(s) for s in "abc"] == [100, 101, 102]
    assert pool.acquire("a") == 100  # idempotent per session
    with pytest.raises(AllocationError):
        pool.acquire("d")
    assert pool.release("b") == 101
    assert pool.release("b") is None
    assert pool.acquire("d") == 101
    pool.reserve("x", 555)
    assert pool.in_use() == {"a": 100, "c": 102, "d": 101, "x": 555}


def test_build_allocator_selects_implementation(tmp_path):
    assert isinstance(build_allocator(load_settings(make_env(tmp_path))), FakeAllocator)
    assert isinstance(build_allocator(load_settings(local_env(tmp_path))), LocalProcessAllocator)
    static = load_settings(
        make_env(tmp_path, DEADAIR_ALLOCATOR="static", DEADAIR_STATIC_SERVERS="h:1")
    )
    assert isinstance(build_allocator(static), StaticAllocator)


def test_default_server_command_template(tmp_path):
    settings = load_settings(
        make_env(
            tmp_path,
            DEADAIR_ALLOCATOR="local",
            DEADAIR_GODOT_BIN="/opt/godot",
            DEADAIR_PROJECT_PATH="/srv/dead_air",
        )
    )
    assert settings.server_cmd == DEFAULT_SERVER_CMD
    cmd = LocalProcessAllocator(settings).build_command("sid-1", 24501)
    assert cmd == (
        '"/opt/godot" --headless --path "/srv/dead_air" -- --server --port=24501 '
        "--session=sid-1 --backend=http://127.0.0.1:8317"
    )
    assert TEST_SECRET not in cmd and TEST_SERVER_KEY not in cmd


def test_static_allocator(tmp_path):
    settings = load_settings(
        make_env(
            tmp_path,
            DEADAIR_ALLOCATOR="static",
            DEADAIR_STATIC_SERVERS="game1.example:24500,game2.example:24500",
        )
    )
    alloc = StaticAllocator(settings)
    assert alloc.allocate(sess("a")) == ("game1.example", 24500)
    assert alloc.allocate(sess("b")) == ("game2.example", 24500)
    assert alloc.allocate(sess("a")) == ("game1.example", 24500)
    with pytest.raises(AllocationError):
        alloc.allocate(sess("c"))
    assert alloc.is_alive(sess("a"))
    alloc.release(sess("a"))
    assert not alloc.is_alive(sess("a"))
    assert alloc.allocate(sess("c")) == ("game1.example", 24500)
    alloc.adopt("z", "game9.example", 1)
    assert alloc.is_alive(sess("z"))


def test_local_allocator_spawns_logs_and_kills(tmp_path):
    settings = load_settings(local_env(tmp_path))
    alloc = LocalProcessAllocator(settings)
    try:
        host, port = alloc.allocate(sess("sess-a"))
        assert host == "127.0.0.1" and 24890 <= port <= 24899
        host_b, port_b = alloc.allocate(sess("sess-b"))
        assert port_b != port
        assert alloc.is_alive(sess("sess-a")) and alloc.is_alive(sess("sess-b"))
        proc_a = alloc._procs["sess-a"]

        log_file = Path(settings.log_dir) / "sess-a.log"
        assert wait_for(lambda: log_file.exists() and b"session:" in log_file.read_bytes())
        text = log_file.read_text()
        assert f"--port={port}" in text and "--session=sess-a" in text
        assert "--backend=http://127.0.0.1:8317" in text
        assert "DEADAIR_TICKET_SECRET set: True" in text
        assert "DEADAIR_SERVER_API_KEY set: True" in text
        assert "session: sess-a" in text
        assert TEST_SECRET not in text and TEST_SERVER_KEY not in text

        alloc.release(sess("sess-a"))
        assert proc_a.poll() is not None  # really dead
        assert not alloc.is_alive(sess("sess-a"))
        assert alloc.pool.in_use() == {"sess-b": port_b}
        alloc.release(sess("sess-a"))  # idempotent

        proc_b = alloc._procs["sess-b"]
        assert alloc.shutdown() == ["sess-b"]
        assert proc_b.poll() is not None
        assert alloc.pool.in_use() == {}
    finally:
        alloc.shutdown()


def test_local_allocator_detects_dead_process(tmp_path):
    settings = load_settings(local_env(tmp_path, DEADAIR_SERVER_CMD=LOCAL_CMD + " --exit-now"))
    alloc = LocalProcessAllocator(settings)
    try:
        alloc.allocate(sess("crashy"))
        assert wait_for(lambda: not alloc.is_alive(sess("crashy")))
    finally:
        alloc.shutdown()


def test_local_allocator_spawn_failure_releases_port(tmp_path):
    settings = load_settings(
        local_env(tmp_path, DEADAIR_GODOT_BIN=str(tmp_path / "does-not-exist.exe"))
    )
    alloc = LocalProcessAllocator(settings)
    with pytest.raises(AllocationError):
        alloc.allocate(sess("nope"))
    assert alloc.pool.in_use() == {}


def test_local_allocator_adopts_sessions_without_handle(tmp_path):
    alloc = LocalProcessAllocator(load_settings(local_env(tmp_path)))
    assert not alloc.is_alive(sess("unknown"))
    alloc.adopt("old", "127.0.0.1", 24890)
    assert alloc.is_alive(sess("old"))  # heartbeats decide for adopted sessions
    assert alloc.pool.in_use() == {"old": 24890}
    alloc.release(sess("old"))
    assert alloc.pool.in_use() == {}


def test_end_to_end_with_local_allocator(app_factory, tmp_path):
    """Full path: create lobby -> real child process -> /ended kills it and frees the port;
    app shutdown terminates the remaining children."""
    env = local_env(tmp_path)
    for key in ("DATABASE_URL", "DEADAIR_LOG_DIR"):
        env.pop(key)
    client = app_factory(**{k: v for k, v in env.items()})
    ctx = client.app.state.ctx
    first = Guest(client, "Host").post("/v1/lobbies", {}).json()
    second = Guest(client, "Other").post("/v1/lobbies", {}).json()
    proc_1 = ctx.allocator._procs[first["session_id"]]
    proc_2 = ctx.allocator._procs[second["session_id"]]
    assert proc_1.poll() is None and proc_2.poll() is None

    r = client.post(
        f"/v1/servers/{first['session_id']}/ended", json={"reason": "done"}, headers=SERVER_HEADERS
    )
    assert r.status_code == 200
    assert proc_1.poll() is not None
    assert ctx.allocator.pool.in_use() == {second["session_id"]: second["port"]}

    client.__exit__(None, None, None)  # clean shutdown
    assert proc_2.poll() is not None
    client.__enter__()  # fixture teardown exits again
    from app.models import GameSession

    with ctx.db.session() as s:
        ended = s.get(GameSession, second["session_id"])
        assert (ended.state, ended.end_reason) == ("ended", "backend_shutdown")
