from __future__ import annotations

import asyncio
import time

from app.models import GameSession
from app.reaper import Reaper, reap_once

from conftest import Guest, heartbeat


def _state(ctx, session_id):
    with ctx.db.session() as s:
        sess = s.get(GameSession, session_id)
        return sess.state, sess.end_reason


def test_healthy_sessions_are_left_alone(client, guest, ctx):
    created = guest().post("/v1/lobbies", {}).json()
    heartbeat(client, created["session_id"], "lobby", ["p"], created["port"])
    assert reap_once(ctx) == []
    assert _state(ctx, created["session_id"])[0] == "lobby"


def test_reaper_ends_session_with_missed_heartbeats(client, guest, ctx):
    host = guest()
    stale = host.post("/v1/lobbies", {}).json()
    fresh = guest().post("/v1/lobbies", {}).json()
    heartbeat(client, stale["session_id"], "in_game", [host.id], stale["port"])
    now = int(time.time())
    assert reap_once(ctx, now=now + 29) == []
    # `fresh` never sent a heartbeat; the fake allocator does not require one
    assert reap_once(ctx, now=now + 32) == [(stale["session_id"], "heartbeat_timeout")]
    assert _state(ctx, stale["session_id"]) == ("ended", "heartbeat_timeout")
    assert _state(ctx, fresh["session_id"])[0] == "lobby"
    # port + "process" released, the other session keeps its port
    assert ctx.allocator.pool.in_use() == {fresh["session_id"]: fresh["port"]}
    assert ctx.allocator.released == [stale["session_id"]]
    assert host.post(f"/v1/lobbies/{stale['code']}/join").status_code == 410


def test_reaper_ends_session_whose_server_never_reported(client, guest, ctx):
    created = guest().post("/v1/lobbies", {}).json()
    ctx.allocator.expects_heartbeat = True  # behave like a real allocator
    now = int(time.time())
    assert reap_once(ctx, now=now + 55) == []
    assert reap_once(ctx, now=now + 62) == [(created["session_id"], "server_never_reported")]
    assert ctx.allocator.pool.in_use() == {}


def test_reaper_ends_session_whose_process_died(client, guest, ctx):
    created = guest().post("/v1/lobbies", {}).json()
    ctx.allocator.kill(created["session_id"])
    assert reap_once(ctx) == [(created["session_id"], "server_process_died")]
    assert ctx.allocator.pool.in_use() == {}


def test_reaper_ends_lobby_empty_past_timeout(client, guest, ctx):
    host = guest()
    abandoned = host.post("/v1/lobbies", {}).json()
    occupied = guest().post("/v1/lobbies", {}).json()
    host.post(f"/v1/lobbies/{abandoned['code']}/leave")
    now = int(time.time())
    assert reap_once(ctx, now=now + 299) == []
    assert reap_once(ctx, now=now + 302) == [(abandoned["session_id"], "empty_timeout")]
    assert _state(ctx, occupied["session_id"])[0] == "lobby"


def test_reaper_empty_timeout_from_heartbeat_player_list(client, guest, ctx):
    """Members hold slots, but nobody is actually connected to the server."""
    created = guest().post("/v1/lobbies", {}).json()
    sid, port = created["session_id"], created["port"]
    heartbeat(client, sid, "lobby", [], port)
    now = int(time.time())
    with ctx.db.session() as s:  # keep the heartbeat itself fresh
        s.get(GameSession, sid).last_heartbeat_at = now + 300
    assert reap_once(ctx, now=now + 302) == [(sid, "empty_timeout")]


def test_empty_timer_is_cleared_when_someone_shows_up(client, guest, ctx):
    host = guest()
    created = host.post("/v1/lobbies", {}).json()
    sid, port = created["session_id"], created["port"]
    heartbeat(client, sid, "lobby", [], port)
    heartbeat(client, sid, "lobby", [host.id], port)
    with ctx.db.session() as s:
        assert s.get(GameSession, sid).empty_since is None


def test_reaper_ends_session_past_max_age(client, guest, ctx):
    host = guest()
    created = host.post("/v1/lobbies", {}).json()
    sid, port = created["session_id"], created["port"]
    heartbeat(client, sid, "in_game", [host.id], port)
    now = int(time.time())
    with ctx.db.session() as s:
        s.get(GameSession, sid).last_heartbeat_at = now + 4 * 3600
    assert reap_once(ctx, now=now + 4 * 3600 - 5) == []
    assert reap_once(ctx, now=now + 4 * 3600 + 5) == [(sid, "max_age_exceeded")]
    assert ctx.allocator.pool.in_use() == {}


def test_reaper_purges_long_ended_sessions(client, guest, ctx):
    created = guest().post("/v1/lobbies", {}).json()
    ctx.allocator.kill(created["session_id"])
    now = int(time.time())
    reap_once(ctx, now=now)
    reap_once(ctx, now=now + 24 * 3600 + 5)
    with ctx.db.session() as s:
        assert s.get(GameSession, created["session_id"]) is None


def test_heartbeat_frees_slots_of_lobby_members_who_never_connected(client, guest, ctx):
    from app.models import SessionMember

    host, ghost = guest(), guest()
    created = host.post("/v1/lobbies", {}).json()
    sid, port = created["session_id"], created["port"]
    ghost.post(f"/v1/lobbies/{created['code']}/join")
    heartbeat(client, sid, "lobby", [host.id], port)
    assert host.get(f"/v1/lobbies/{created['code']}").json()["player_count"] == 2  # within grace
    with ctx.db.session() as s:
        for m in s.query(SessionMember).filter_by(session_id=sid, player_id=ghost.id):
            m.last_ticket_at -= 200
    heartbeat(client, sid, "lobby", [host.id], port)
    assert host.get(f"/v1/lobbies/{created['code']}").json()["player_count"] == 1
    # the ghost can simply join again
    assert ghost.post(f"/v1/lobbies/{created['code']}/join").status_code == 200


def test_background_reaper_task_runs(app_factory):
    client = app_factory(DEADAIR_REAPER_ENABLED=1, DEADAIR_REAPER_INTERVAL="0.05")
    ctx = client.app.state.ctx
    created = Guest(client, "Host").post("/v1/lobbies", {}).json()
    ctx.allocator.kill(created["session_id"])
    deadline = time.time() + 5
    while time.time() < deadline and _state(ctx, created["session_id"])[0] != "ended":
        time.sleep(0.05)
    assert _state(ctx, created["session_id"]) == ("ended", "server_process_died")


def test_reaper_start_stop(ctx):
    async def scenario():
        reaper = Reaper(ctx)
        reaper.start()
        await asyncio.sleep(0.05)
        await reaper.stop()
        await reaper.stop()  # idempotent

    asyncio.run(scenario())
