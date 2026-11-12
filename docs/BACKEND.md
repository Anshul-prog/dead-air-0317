# DEAD AIR: 03:17 - Backend API reference

Base URL (development): `http://127.0.0.1:8317`. All bodies are JSON.
Source: `backend/`. Interactive docs at `/docs` in development.

## Flow

1. Client: `POST /v1/auth/guest` -> `player_id` + `token` (keep the token; valid 30 days).
2. Client: create a lobby, join one by code, or use matchmaking -> `LobbyJoin`.
3. Client connects with ENet to `host:port` (UDP) and presents `ticket` within 60 s.
4. Game server verifies the ticket with the shared secret (format below), then
   reports to the backend with heartbeats and finally `ended`.
5. Lost connection: the client calls `POST /v1/lobbies/{code}/join` again and gets a
   fresh ticket for the same session (works while the match is in progress).

## Errors

Errors are `{"detail": "<message>"}` with the HTTP status; validation errors (422)
carry FastAPI's standard `detail` list.

| Status | Meaning |
|---|---|
| 401 | missing / invalid / expired player token, or bad `X-Server-Key` |
| 403 | match already in progress and caller is not a member |
| 404 | unknown lobby code / unknown session |
| 409 | lobby full (4 members) |
| 410 | session has ended |
| 422 | request validation failed |
| 429 | rate limited; `Retry-After` header gives seconds |
| 503 | no game-server capacity (no free port / server could not start) |

## Player endpoints

All except `/health` and `/v1/auth/guest` require `Authorization: Bearer <token>`.

### GET /health
`{"status": "ok", "version": "0.1.0"}`. Not rate limited.

### POST /v1/auth/guest
Request: `{"display_name": "Night Owl"}`
Response 200: `{"player_id": "<uuid>", "token": "<player token>"}`

The name is sanitized: Unicode NFKC, only letters, digits, space, `_`, `-`, `.`
are kept, whitespace is collapsed and trimmed. The result must be 1-20
characters, otherwise 422. Each call creates a new guest player.

### POST /v1/lobbies
Request (all optional): `{"public": false, "region": "local"}`
Response 200: `LobbyJoin`. The caller becomes the owner. A game server is
allocated immediately. `region`: 1-32 chars of `a-z 0-9 _ -` (lowercased).

### POST /v1/lobbies/{code}/join
Response 200: `LobbyJoin`. Code lookup is case-insensitive.

- 404 unknown code, 410 session ended, 409 full, 403 in progress and not a member.
- A member may always join again (lobby or in_game) and receives a fresh ticket:
  this is the reconnect path.

### POST /v1/matchmaking/find
Request (optional): `{"region": "local"}`. Response 200: `LobbyJoin`.

Joins a public session in state `lobby` with a free slot - fullest first, then
same region, then oldest. If none exists, creates a new public session.

### GET /v1/lobbies/{code}
Response 200:
`{"code": "CV96T5", "state": "lobby", "public": false, "region": "local", "player_count": 1, "max_players": 4}`

`state` is `lobby`, `in_game` or `ended` (an ended session is still readable
here for 24 h; joining it gives 410).

### POST /v1/lobbies/{code}/leave
Response 204, no body. Frees the caller's slot only while the state is `lobby`;
in other states it is a no-op so the player can still reconnect. Idempotent.
If the owner leaves a lobby, the longest-present member becomes owner.

### LobbyJoin

    {
      "code": "CV96T5",
      "session_id": "49f1182a-ed0a-4236-b6fe-f56bd4af81e9",
      "host": "127.0.0.1",
      "port": 24500,
      "ticket": "<payload_b64>.<sig>",
      "ticket_expires_at": 1794425030,
      "is_owner": true
    }

Invitation codes: 6 characters from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`, unique
among sessions that have not ended.

A player holds one lobby slot at a time: creating or joining a session removes
them from other sessions that are still in state `lobby`.

## Game-server endpoints

Require header `X-Server-Key: <DEADAIR_SERVER_API_KEY>`. Not subject to the
player rate limits; failed key attempts are limited per IP.

### POST /v1/servers/{session_id}/heartbeat
Request: `{"state": "lobby" | "in_game" | "ended", "players": ["<player_id>", ...], "port": 24500}`
Response 200: `{"ok": true}`

- Send every 5-10 s. After 30 s without a heartbeat the session is ended and the
  process is killed. A freshly started server has 60 s to send its first one.
- `state` drives the lobby state (`in_game` closes the lobby to new players).
  `"ended"` is equivalent to calling `ended`.
- `players` is the list of currently connected player ids. An empty list for
  300 s ends the session. In state `lobby`, members who are not connected and
  whose last ticket is older than 90 s lose their slot.
- 404 unknown session; 410 the session has already ended - the server should
  shut down.

### POST /v1/servers/{session_id}/ended
Request: `{"reason": "match_complete"}`. Response 200: `{"ok": true}`.
Marks the session ended, releases its port and terminates the process if it is
still running. Idempotent.

## Join ticket format

The Godot server verifies tickets with `DEADAIR_TICKET_SECRET` (it receives the
secret in its environment).

    payload_json = compact UTF-8 JSON, keys in this order:
                   {"sid": session_id, "pid": player_id, "name": display_name,
                    "exp": <unix seconds, int>, "owner": bool}
    payload_b64  = base64 urlsafe (RFC 4648 section 5: '-' and '_') of payload_json,
                   WITHOUT '=' padding
    sig          = lowercase hex of HMAC-SHA256(key = secret as UTF-8 bytes,
                                                message = payload_b64 as ASCII bytes)
    ticket       = payload_b64 + "." + sig

Verification on the game server:

1. Split at the single `.`; recompute `sig` over the received `payload_b64` text
   and compare (constant time if possible). Never re-serialize the JSON to check
   the signature.
2. Re-add padding (`=` until length is a multiple of 4), base64url-decode, parse JSON.
3. Reject if `exp <= now`, or if `sid` is not this server's session id.
4. Use `pid` as the player identity, `name` as display name, `owner` for host rights.

Non-ASCII names are written as raw UTF-8 in the JSON (not `\u` escapes).
Tickets live 60 s and are not single-use: the server should refuse a second
simultaneous connection for the same `pid` (or replace the old one).

### Test vector

Also in `backend/tests/ticket_vector.json` (with a second, non-ASCII vector
under `unicode_vector`).

    secret       test-vector-secret-03:17
    payload_json {"sid":"11111111-2222-4333-8444-555555555555","pid":"aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee","name":"Radio Host","exp":2000000000,"owner":true}
    payload_b64  eyJzaWQiOiIxMTExMTExMS0yMjIyLTQzMzMtODQ0NC01NTU1NTU1NTU1NTUiLCJwaWQiOiJhYWFhYWFhYS1iYmJiLTRjY2MtOGRkZC1lZWVlZWVlZWVlZWUiLCJuYW1lIjoiUmFkaW8gSG9zdCIsImV4cCI6MjAwMDAwMDAwMCwib3duZXIiOnRydWV9
    sig          7fc0920d740b154bc1543d2ab07b4dda793f0cadb71ba798a126cf2f83de4f47
    ticket       <payload_b64>.<sig>

`exp` 2000000000 is 2033-05-18, so the vector verifies as unexpired.

## Player token

Opaque to clients. Same shape as a ticket, but the payload is
`{"pid", "exp", "typ": "player"}` and the HMAC is computed over
`"player." + payload_b64`, so a player token can never pass as a join ticket
(and the reverse). Valid 30 days. Game servers never see it.

## Game-server launch contract

With `DEADAIR_ALLOCATOR=local` the backend starts, per session:

    "{godot}" --headless --path "{project}" -- --server --port={port} --session={session_id} --backend={backend_url}

Environment given to the process: `DEADAIR_TICKET_SECRET`,
`DEADAIR_SERVER_API_KEY`, `DEADAIR_SESSION_ID`. Output goes to
`backend/logs/<session_id>.log`. Secrets are never put on the command line.

## Rate limits

In memory, per minute, both per IP and per player: 30 general, 10 for
create / join / find. Guest auth counts against the per-IP general limit.
`/health` and authenticated game-server calls are exempt.

## Identity providers

`backend/app/identity.py` defines `IdentityProvider.authenticate(credentials) -> Identity`.
`GuestIdentityProvider` is implemented. `SteamIdentityProvider` and
`EpicIdentityProvider` are stubs that raise `NotImplementedError`; their
docstrings describe what to verify. Adding one means implementing the class and
adding one route next to `/v1/auth/guest` - tokens, lobbies and tickets are unchanged.
