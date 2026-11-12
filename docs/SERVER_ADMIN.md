# DEAD AIR: 03:17 - Server administration

## Status: nothing is deployed

There is no public backend, no public game server, no domain, no TLS
certificate and no hosted database. Everything described here has only been run
on a developer machine. To put the game online you must provide the
infrastructure listed under "What you still need".

Verified so far: the backend test suite and an end-to-end HTTP run on Windows
with SQLite. Not verified: PostgreSQL, the Docker image build, the compose
stack, and the `deadair-server` image (it does not exist yet).

## Components

| Component | What it is | Network |
|---|---|---|
| backend | FastAPI service in `backend/` | TCP 8317 (HTTP) |
| database | SQLite file (dev) or PostgreSQL | internal only |
| game servers | headless Godot, one process per session | UDP 24500-24599 |

Clients talk HTTP(S) to the backend and ENet/UDP directly to a game server.
Game servers talk HTTP to the backend (heartbeat, ended).

## Environment variables

All configuration is environment variables (`backend/.env.example` is the full
list; `backend/.env` is loaded automatically).

| Variable | Default | Notes |
|---|---|---|
| `DEADAIR_ENV` | `development` | `production` enforces the secret checks below |
| `DATABASE_URL` | `sqlite:///./deadair.db` | e.g. `postgresql+psycopg2://user:pass@host:5432/deadair` |
| `DEADAIR_TICKET_SECRET` | insecure dev value | HMAC key; game servers need the same value |
| `DEADAIR_SERVER_API_KEY` | insecure dev value | game servers send it as `X-Server-Key` |
| `DEADAIR_PUBLIC_HOST` | `127.0.0.1` | address clients are told to connect to |
| `DEADAIR_PORT_MIN` / `DEADAIR_PORT_MAX` | `24500` / `24599` | UDP port pool = max concurrent sessions |
| `DEADAIR_ALLOCATOR` | `local` | `local`, `static`, `fake` |
| `DEADAIR_STATIC_SERVERS` | empty | `host:port,host:port` for `static` |
| `DEADAIR_SERVER_CMD` | Godot headless template | placeholders `{godot} {project} {port} {session_id} {backend_url}` |
| `DEADAIR_GODOT_BIN` | `tools/godot/Godot_v4.7.2-stable_win64_console.exe` | game-server executable |
| `DEADAIR_PROJECT_PATH` | project root | passed as `--path` |
| `DEADAIR_BACKEND_URL` | `http://127.0.0.1:8317` | how game servers reach the backend |
| `DEADAIR_LOG_DIR` | `backend/logs` | `<session_id>.log` per game server |
| `DEADAIR_TICKET_TTL` | `60` | seconds |
| `DEADAIR_HEARTBEAT_TIMEOUT` | `30` | seconds without heartbeat before a session is ended |
| `DEADAIR_SERVER_STARTUP_TIMEOUT` | `60` | time a new server has to send its first heartbeat |
| `DEADAIR_EMPTY_LOBBY_TIMEOUT` | `300` | seconds with nobody connected |
| `DEADAIR_MAX_SESSION_AGE` | `14400` | 4 h hard limit |
| `DEADAIR_REAPER_INTERVAL` | `5` | seconds between cleanup passes |
| `DEADAIR_RATE_GENERAL` / `DEADAIR_RATE_STRICT` | `30` / `10` | requests per minute |
| `DEADAIR_TRUST_PROXY` | `0` | `1` = take client IP from `X-Forwarded-For` |
| `DEADAIR_CORS_ORIGINS` | empty | CORS stays off unless set |

### Production secrets

With `DEADAIR_ENV=production` the backend refuses to start if either secret is
the development default, shorter than 32 characters, or if both are equal. The
`fake` allocator is refused too. Generate secrets with:

    python -c "import secrets; print(secrets.token_urlsafe(48))"

Rotating `DEADAIR_TICKET_SECRET` invalidates every player token (clients must
authenticate again) and requires restarting game servers.

## Running

### Directly (single host, recommended first deployment)

The backend and the game servers run on the same machine; the backend spawns
one game-server process per session (`DEADAIR_ALLOCATOR=local`).

    cd backend
    python -m venv .venv && .venv/bin/pip install -r requirements.txt
    export DEADAIR_ENV=production DEADAIR_TICKET_SECRET=... DEADAIR_SERVER_API_KEY=...
    export DATABASE_URL=postgresql+psycopg2://deadair:...@127.0.0.1:5432/deadair
    export DEADAIR_PUBLIC_HOST=<public IP or DNS name>
    export DEADAIR_GODOT_BIN=/srv/deadair/deadair_server.x86_64
    export DEADAIR_SERVER_CMD='"{godot}" --headless -- --server --port={port} --session={session_id} --backend={backend_url}'
    .venv/bin/uvicorn app.main:app --host 127.0.0.1 --port 8317 --workers 1

Run it under a process supervisor (systemd or similar). On a clean shutdown
(SIGTERM / Ctrl+C) the backend terminates all game servers it started and marks
their sessions ended.

Always `--workers 1`. Port pool, process handles, rate limiter and the session
lock are in memory; a second worker would hand out the same ports.

### Docker Compose

`backend/docker-compose.yml` defines `postgres`, `backend` and `deadair-server`.

    cd backend
    cp .env.example .env     # set POSTGRES_PASSWORD, both secrets, DEADAIR_PUBLIC_HOST, DEADAIR_STATIC_SERVERS
    docker compose up -d --build
    docker compose --profile gameserver up -d     # once the deadair-server image exists

The backend container cannot start Godot processes, so compose uses
`DEADAIR_ALLOCATOR=static`: the backend hands out the addresses in
`DEADAIR_STATIC_SERVERS` and each one hosts one session at a time.

Limitation of static mode: a static server is not started with `--session=`.
It has to learn its session id from the first valid ticket (`sid`) and use it
for heartbeats, and return to idle after the session ends. Until the game
server supports that, use the single-host setup above, or build one image that
contains both the backend and the Linux export and run it with the `local`
allocator (publish UDP 24500-24599 from that container).

### Game server image

`deadair-server` is not produced by anything in `backend/`. Build it from the
Godot Linux dedicated-server export, roughly:

    FROM debian:bookworm-slim
    RUN useradd --system --uid 10001 deadair
    COPY deadair_server.x86_64 deadair_server.pck /srv/deadair/
    USER deadair
    ENTRYPOINT ["/srv/deadair/deadair_server.x86_64", "--headless", "--"]

## Firewall

| Port | Protocol | Open to | Purpose |
|---|---|---|---|
| 24500-24599 | UDP | internet | game traffic (`DEADAIR_PORT_MIN`-`DEADAIR_PORT_MAX`) |
| 443 | TCP | internet | HTTPS reverse proxy in front of the backend |
| 8317 | TCP | proxy and game servers only | backend HTTP |
| 5432 | TCP | backend only | PostgreSQL |

Windows example:

    New-NetFirewallRule -DisplayName "DEAD AIR game" -Direction Inbound -Protocol UDP -LocalPort 24500-24599 -Action Allow

Linux example: `ufw allow 24500:24599/udp`.

Behind NAT / a home router the UDP range must be forwarded and
`DEADAIR_PUBLIC_HOST` set to the public address.

The backend speaks plain HTTP. Player tokens and tickets are bearer
credentials, so terminate TLS in a reverse proxy (Caddy, nginx, a cloud load
balancer) and set `DEADAIR_TRUST_PROXY=1` only if that proxy overwrites
`X-Forwarded-For`; otherwise clients could spoof their IP for rate limiting.

## Capacity and scaling

One session uses one UDP port and one Godot process. The default range allows
100 concurrent sessions per host; real capacity depends on CPU and memory per
server process, which has not been measured.

Scaling to more hosts is not implemented. The code is prepared for it:

- `backend/app/allocator.py` defines the `Allocator` interface
  (`allocate`, `release`, `is_alive`, `adopt`, `shutdown`). The host chosen for
  a session is stored in the database and returned to clients, so sessions can
  live on any machine.
- To add hosts, write an allocator that asks a small agent on each game host to
  start / stop a server (the agent can reuse `LocalProcessAllocator`), or one
  that calls a fleet service (Agones, GameLift, Hathora, ...), and register it
  in `build_allocator`. Pick the host by region and free capacity inside
  `allocate`.
- Game servers on other hosts need `DEADAIR_BACKEND_URL` to be reachable from
  them and the same two secrets.
- The backend itself is single-process. Running several backend instances would
  require moving the rate limiter, port pool and session lock into shared
  storage (Redis or database row locks). That work has not been done.

## Operations

- Health: `GET /health`.
- Logs: backend on stdout; game servers in `DEADAIR_LOG_DIR/<session_id>.log`
  (not rotated or deleted automatically).
- The reaper ends a session when its server misses heartbeats for 30 s, its
  process dies, nobody has been connected for 300 s, or it is older than 4 h.
  The reason is stored in `sessions.end_reason`. Ended sessions are deleted
  after 24 h.
- Backend restart: sessions still in the database keep their ports reserved and
  are judged by heartbeats alone (the process handles are gone). After a crash
  (not a clean shutdown) on the `local` allocator, orphaned game-server
  processes are not killed by the backend; they should exit on their own when
  heartbeats return 410, or be killed manually.
- Database schema is created with `create_all` at startup. There are no
  migrations yet; add Alembic before changing the schema of a live database.
- Guest player rows are never deleted.

## What you still need

- A host (VM or dedicated server) with a public IP and the UDP range open.
- The Godot Linux dedicated-server export and, for compose, the `deadair-server` image.
- A PostgreSQL instance and backups.
- A domain name, TLS certificate and reverse proxy for the backend.
- Secret storage for the two secrets.
- Process supervision, log rotation, monitoring and alerting.
- DDoS protection for the UDP ports if the game is public.
- Steam / Epic identity, if wanted: only stubs exist.
