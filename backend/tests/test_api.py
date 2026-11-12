from __future__ import annotations

import re
import time
import uuid

from app.tickets import verify_ticket

from conftest import SERVER_HEADERS, TEST_SECRET, TEST_SERVER_KEY, Guest, heartbeat

CODE_RE = re.compile(r"^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$")
LOBBY_JOIN_KEYS = {
    "code", "session_id", "host", "port", "ticket", "ticket_expires_at", "is_owner",
}


# ------------------------------------------------------------------ basics
def test_health(client):
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json()["status"] == "ok"
    assert r.json()["version"]


def test_cors_disabled_by_default(client):
    r = client.get("/health", headers={"Origin": "https://evil.example"})
    assert "access-control-allow-origin" not in r.headers


# ------------------------------------------------------------------ guest auth
def test_guest_auth(client):
    r = client.post("/v1/auth/guest", json={"display_name": "  Night   Owl\t"})
    assert r.status_code == 200
    body = r.json()
    assert set(body) == {"player_id", "token"}
    uuid.UUID(body["player_id"])
    # the token works, and the sanitized name ends up in the ticket
    r = client.post("/v1/lobbies", json={}, headers={"Authorization": f"Bearer {body['token']}"})
    assert r.status_code == 200
    payload = verify_ticket(TEST_SECRET, r.json()["ticket"])
    assert payload["name"] == "Night Owl"
    assert payload["pid"] == body["player_id"]


def test_guest_auth_validation(client):
    for bad in ["", "   ", "x" * 21, "<<<>>>", "\x00\x01"]:
        r = client.post("/v1/auth/guest", json={"display_name": bad})
        assert r.status_code == 422, bad
    assert client.post("/v1/auth/guest", json={}).status_code == 422
    assert client.post("/v1/auth/guest", json={"display_name": 5}).status_code == 422
    r = client.post("/v1/auth/guest", json={"display_name": "<b>Eve</b>;DROP"})
    assert r.status_code == 200


def test_player_endpoints_require_token(client, guest):
    assert client.post("/v1/lobbies", json={}).status_code == 401
    assert client.post("/v1/matchmaking/find", json={}).status_code == 401
    assert client.get("/v1/lobbies/ABCDEF").status_code == 401
    bad = {"Authorization": "Bearer not-a-token"}
    assert client.post("/v1/lobbies", json={}, headers=bad).status_code == 401
    g = guest()
    tampered = {"Authorization": f"Bearer {g.token[:-1]}{'0' if g.token[-1] != '0' else '1'}"}
    assert client.post("/v1/lobbies", json={}, headers=tampered).status_code == 401
    # the server key is not a player credential
    assert client.post("/v1/lobbies", json={}, headers=SERVER_HEADERS).status_code == 401


# ------------------------------------------------------------------ create
def test_create_lobby(guest, ctx):
    g = guest("Host")
    before = int(time.time())
    r = g.post("/v1/lobbies", {"public": False, "region": "local"})
    assert r.status_code == 200, r.text
    body = r.json()
    assert set(body) == LOBBY_JOIN_KEYS
    assert CODE_RE.match(body["code"])
    assert body["host"] == "127.0.0.1"
    assert 24500 <= body["port"] <= 24599
    assert body["is_owner"] is True
    assert before + 59 <= body["ticket_expires_at"] <= int(time.time()) + 60
    payload = verify_ticket(TEST_SECRET, body["ticket"])
    assert payload == {
        "sid": body["session_id"],
        "pid": g.id,
        "name": "Host",
        "exp": body["ticket_expires_at"],
        "owner": True,
    }
    info = g.get(f"/v1/lobbies/{body['code']}").json()
    assert info == {
        "code": body["code"],
        "state": "lobby",
        "public": False,
        "region": "local",
        "player_count": 1,
        "max_players": 4,
    }


def test_create_lobby_defaults_and_validation(guest):
    g = guest()
    r = g.post("/v1/lobbies")  # no body at all
    assert r.status_code == 200
    assert g.get(f"/v1/lobbies/{r.json()['code']}").json()["public"] is False
    assert g.post("/v1/lobbies", {"region": "bad region!"}).status_code == 422
    assert g.post("/v1/lobbies", {"region": "x" * 33}).status_code == 422
    assert g.post("/v1/lobbies", {"public": "maybe"}).status_code == 422


def test_sessions_get_distinct_ports_and_codes(guest):
    joins = [guest().post("/v1/lobbies", {}).json() for _ in range(5)]
    assert len({j["port"] for j in joins}) == 5
    assert len({j["code"] for j in joins}) == 5
    assert len({j["session_id"] for j in joins}) == 5


def test_no_capacity_returns_503(app_factory):
    client = app_factory(DEADAIR_PORT_MIN=24500, DEADAIR_PORT_MAX=24501)
    for _ in range(2):
        assert Guest(client, "A").post("/v1/lobbies", {}).status_code == 200
    assert Guest(client, "A").post("/v1/lobbies", {}).status_code == 503


# ------------------------------------------------------------------ join
def test_join_lobby_case_insensitive(guest):
    host, friend = guest("Host"), guest("Friend")
    created = host.post("/v1/lobbies", {}).json()
    r = friend.post(f"/v1/lobbies/{created['code'].lower()}/join")
    assert r.status_code == 200, r.text
    body = r.json()
    assert set(body) == LOBBY_JOIN_KEYS
    assert body["code"] == created["code"]
    assert body["session_id"] == created["session_id"]
    assert (body["host"], body["port"]) == (created["host"], created["port"])
    assert body["is_owner"] is False
    payload = verify_ticket(TEST_SECRET, body["ticket"])
    assert payload["pid"] == friend.id and payload["owner"] is False
    assert payload["sid"] == created["session_id"]
    assert host.get(f"/v1/lobbies/{created['code']}").json()["player_count"] == 2


def test_join_invalid_code_404(guest):
    g = guest()
    assert g.post("/v1/lobbies/ZZZZZZ/join").status_code == 404
    assert g.post("/v1/lobbies/abc/join").status_code == 404
    assert g.post("/v1/lobbies/O0O0O0/join").status_code == 404  # not in the alphabet
    assert g.get("/v1/lobbies/ZZZZZZ").status_code == 404


def test_full_lobby_409_on_fifth_player(guest):
    host = guest()
    code = host.post("/v1/lobbies", {}).json()["code"]
    for _ in range(3):
        assert guest().post(f"/v1/lobbies/{code}/join").status_code == 200
    assert host.get(f"/v1/lobbies/{code}").json()["player_count"] == 4
    fifth = guest()
    r = fifth.post(f"/v1/lobbies/{code}/join")
    assert r.status_code == 409
    assert "ticket" not in r.text
    # existing members can still re-join a full lobby
    assert host.post(f"/v1/lobbies/{code}/join").status_code == 200
    assert host.get(f"/v1/lobbies/{code}").json()["player_count"] == 4


def test_rejoin_is_idempotent_and_keeps_ownership(guest):
    host, friend = guest(), guest()
    code = host.post("/v1/lobbies", {}).json()["code"]
    friend.post(f"/v1/lobbies/{code}/join")
    r = host.post(f"/v1/lobbies/{code}/join")
    assert r.status_code == 200 and r.json()["is_owner"] is True
    assert friend.post(f"/v1/lobbies/{code}/join").json()["is_owner"] is False
    assert host.get(f"/v1/lobbies/{code}").json()["player_count"] == 2


def test_reconnect_rejoin_while_in_game(client, guest):
    host, friend = guest("Host"), guest("Friend")
    created = host.post("/v1/lobbies", {}).json()
    first = friend.post(f"/v1/lobbies/{created['code']}/join").json()
    r = heartbeat(client, created["session_id"], "in_game", [host.id, friend.id], created["port"])
    assert r.status_code == 200 and r.json() == {"ok": True}
    assert host.get(f"/v1/lobbies/{created['code']}").json()["state"] == "in_game"

    time.sleep(1.1)  # so the fresh ticket gets a later expiry
    r = friend.post(f"/v1/lobbies/{created['code']}/join")
    assert r.status_code == 200, r.text
    again = r.json()
    assert again["session_id"] == created["session_id"]
    assert again["port"] == created["port"]
    assert again["ticket"] != first["ticket"]
    assert again["ticket_expires_at"] > first["ticket_expires_at"]
    payload = verify_ticket(TEST_SECRET, again["ticket"])
    assert payload["pid"] == friend.id and payload["sid"] == created["session_id"]
    # the owner can reconnect too and is still the owner
    assert host.post(f"/v1/lobbies/{created['code']}/join").json()["is_owner"] is True


def test_non_member_join_in_game_403(client, guest):
    host, stranger = guest(), guest()
    created = host.post("/v1/lobbies", {}).json()
    heartbeat(client, created["session_id"], "in_game", [host.id], created["port"])
    r = stranger.post(f"/v1/lobbies/{created['code']}/join")
    assert r.status_code == 403
    assert host.get(f"/v1/lobbies/{created['code']}").json()["player_count"] == 1


def test_join_ended_session_410(client, guest):
    host, late = guest(), guest()
    created = host.post("/v1/lobbies", {}).json()
    r = client.post(
        f"/v1/servers/{created['session_id']}/ended", json={"reason": "done"},
        headers=SERVER_HEADERS,
    )
    assert r.status_code == 200
    assert late.post(f"/v1/lobbies/{created['code']}/join").status_code == 410
    assert host.post(f"/v1/lobbies/{created['code']}/join").status_code == 410
    assert host.get(f"/v1/lobbies/{created['code']}").json()["state"] == "ended"


# ------------------------------------------------------------------ leave
def test_leave_frees_slot_only_in_lobby(client, guest):
    host, a, b = guest(), guest(), guest()
    created = host.post("/v1/lobbies", {}).json()
    code = created["code"]
    a.post(f"/v1/lobbies/{code}/join")
    r = a.post(f"/v1/lobbies/{code}/leave")
    assert r.status_code == 204 and r.content == b""
    assert host.get(f"/v1/lobbies/{code}").json()["player_count"] == 1
    assert a.post(f"/v1/lobbies/{code}/leave").status_code == 204  # idempotent
    assert a.post("/v1/lobbies/ZZZZZZ/leave").status_code == 404

    b.post(f"/v1/lobbies/{code}/join")
    heartbeat(client, created["session_id"], "in_game", [host.id, b.id], created["port"])
    assert b.post(f"/v1/lobbies/{code}/leave").status_code == 204
    # slot is kept while in_game, so b can still reconnect
    assert host.get(f"/v1/lobbies/{code}").json()["player_count"] == 2
    assert b.post(f"/v1/lobbies/{code}/join").status_code == 200


def test_owner_leaving_transfers_ownership(guest):
    host, friend = guest(), guest()
    code = host.post("/v1/lobbies", {}).json()["code"]
    friend.post(f"/v1/lobbies/{code}/join")
    host.post(f"/v1/lobbies/{code}/leave")
    assert friend.post(f"/v1/lobbies/{code}/join").json()["is_owner"] is True
    assert host.post(f"/v1/lobbies/{code}/join").json()["is_owner"] is False


def test_creating_a_new_lobby_leaves_the_old_one(guest):
    host, friend = guest(), guest()
    code = host.post("/v1/lobbies", {}).json()["code"]
    friend.post(f"/v1/lobbies/{code}/join")
    friend.post("/v1/lobbies", {})
    assert host.get(f"/v1/lobbies/{code}").json()["player_count"] == 1


# ------------------------------------------------------------------ matchmaking
def test_matchmaking_fills_existing_public_lobby_then_creates_new(guest):
    players = [guest() for _ in range(5)]
    results = [p.post("/v1/matchmaking/find", {"region": "local"}) for p in players]
    assert all(r.status_code == 200 for r in results)
    joins = [r.json() for r in results]
    assert all(set(j) == LOBBY_JOIN_KEYS for j in joins)
    first = joins[0]
    assert first["is_owner"] is True
    # players 2-4 fill the first lobby
    assert [j["session_id"] for j in joins[:4]] == [first["session_id"]] * 4
    assert [j["is_owner"] for j in joins[1:4]] == [False] * 3
    info = players[0].get(f"/v1/lobbies/{first['code']}").json()
    assert info["public"] is True and info["player_count"] == 4
    # the 5th player gets a brand new public lobby
    assert joins[4]["session_id"] != first["session_id"]
    assert joins[4]["is_owner"] is True
    info = players[4].get(f"/v1/lobbies/{joins[4]['code']}").json()
    assert info["public"] is True and info["player_count"] == 1


def test_matchmaking_ignores_private_and_in_game_sessions(client, guest):
    private_host, public_host, seeker = guest(), guest(), guest()
    private = private_host.post("/v1/lobbies", {"public": False}).json()
    public = public_host.post("/v1/lobbies", {"public": True}).json()
    heartbeat(client, public["session_id"], "in_game", [public_host.id], public["port"])
    found = seeker.post("/v1/matchmaking/find", {}).json()
    assert found["session_id"] not in (private["session_id"], public["session_id"])
    assert found["is_owner"] is True


def test_matchmaking_prefers_fullest_then_same_region(guest):
    a_host, a_friend, b_host = guest(), guest(), guest()
    a = a_host.post("/v1/lobbies", {"public": True, "region": "eu"}).json()
    a_friend.post(f"/v1/lobbies/{a['code']}/join")
    b = b_host.post("/v1/lobbies", {"public": True, "region": "us"}).json()
    # fullest wins even across regions
    assert guest().post("/v1/matchmaking/find", {"region": "us"}).json()["session_id"] == a["session_id"]
    assert guest().post("/v1/matchmaking/find", {"region": "us"}).json()["session_id"] == a["session_id"]
    # a is now full -> b
    assert guest().post("/v1/matchmaking/find", {"region": "eu"}).json()["session_id"] == b["session_id"]

    # tie on player count -> same region wins
    c_host, d_host = guest(), guest()
    c = c_host.post("/v1/lobbies", {"public": True, "region": "asia"}).json()
    d_host.post("/v1/lobbies", {"public": True, "region": "sa"})
    b_host.post(f"/v1/lobbies/{b['code']}/leave")
    # b has 1 player (us), c has 1 (asia), d has 1 (sa)
    assert guest().post("/v1/matchmaking/find", {"region": "asia"}).json()["session_id"] == c["session_id"]


# ------------------------------------------------------------------ game servers
def test_heartbeat_auth(client, guest):
    host = guest()
    created = host.post("/v1/lobbies", {}).json()
    sid, port = created["session_id"], created["port"]
    assert heartbeat(client, sid, port=port, headers={}).status_code == 401
    assert heartbeat(client, sid, port=port, headers={"X-Server-Key": "wrong"}).status_code == 401
    # a player token is not a server credential
    assert heartbeat(client, sid, port=port, headers=host.headers).status_code == 401
    assert client.post(f"/v1/servers/{sid}/ended", json={"reason": "x"}).status_code == 401
    ok = heartbeat(client, sid, "lobby", [host.id], port)
    assert ok.status_code == 200 and ok.json() == {"ok": True}
    assert TEST_SERVER_KEY not in ok.text
    assert heartbeat(client, str(uuid.uuid4()), port=port).status_code == 404
    bad = client.post(
        f"/v1/servers/{sid}/heartbeat",
        json={"state": "paused", "players": [], "port": port},
        headers=SERVER_HEADERS,
    )
    assert bad.status_code == 422


def test_server_auth_failures_are_rate_limited(app_factory):
    client = app_factory(DEADAIR_RATE_STRICT=3)
    sid = str(uuid.uuid4())
    codes = [
        heartbeat(client, sid, headers={"X-Server-Key": "guess"}).status_code for _ in range(5)
    ]
    assert codes == [401, 401, 401, 429, 429]


def test_ended_releases_port(client, guest, ctx):
    host = guest()
    created = host.post("/v1/lobbies", {}).json()
    sid, port = created["session_id"], created["port"]
    assert ctx.allocator.pool.in_use() == {sid: port}
    r = client.post(f"/v1/servers/{sid}/ended", json={"reason": "match_complete"}, headers=SERVER_HEADERS)
    assert r.status_code == 200 and r.json() == {"ok": True}
    assert ctx.allocator.pool.in_use() == {}
    assert ctx.allocator.released == [sid]
    assert host.get(f"/v1/lobbies/{created['code']}").json()["state"] == "ended"
    # idempotent; and a late heartbeat is told the session is gone
    assert client.post(f"/v1/servers/{sid}/ended", json={"reason": "again"}, headers=SERVER_HEADERS).status_code == 200
    assert ctx.allocator.released == [sid]
    assert heartbeat(client, sid, port=port).status_code == 410
    assert client.post(f"/v1/servers/{uuid.uuid4()}/ended", json={"reason": "x"}, headers=SERVER_HEADERS).status_code == 404


def test_heartbeat_state_ended_ends_session(client, guest, ctx):
    created = guest().post("/v1/lobbies", {}).json()
    assert heartbeat(client, created["session_id"], "ended", [], created["port"]).status_code == 200
    assert ctx.allocator.pool.in_use() == {}


def test_ended_code_can_be_reused_by_lookup_rules(client, guest):
    """Codes are unique among non-ended sessions only: the live session wins the lookup."""
    host = guest()
    created = host.post("/v1/lobbies", {}).json()
    client.post(f"/v1/servers/{created['session_id']}/ended", json={"reason": "x"}, headers=SERVER_HEADERS)
    ctx = client.app.state.ctx
    from app.models import GameSession

    other = guest().post("/v1/lobbies", {}).json()
    with ctx.db.session() as s:
        s.get(GameSession, other["session_id"]).code = created["code"]
    r = guest().post(f"/v1/lobbies/{created['code']}/join")
    assert r.status_code == 200 and r.json()["session_id"] == other["session_id"]


# ------------------------------------------------------------------ misc security
def test_no_secrets_in_responses(client, guest):
    g = guest()
    texts = [
        client.get("/health").text,
        g.post("/v1/lobbies", {}).text,
        g.post("/v1/matchmaking/find", {}).text,
        client.get("/openapi.json").text,
    ]
    for text in texts:
        assert TEST_SECRET not in text
        assert TEST_SERVER_KEY not in text
