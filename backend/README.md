# DEAD AIR: 03:17 - backend

Lobby, matchmaking and game-session allocation service for the 1-4 player co-op
game. FastAPI + SQLAlchemy; SQLite for local development, PostgreSQL in
production. It hands clients a signed join ticket and the address of an
authoritative headless Godot server that it starts (or picks) for the session.

Nothing is deployed publicly. This directory runs on your machine or on a host
you provide - see `../docs/SERVER_ADMIN.md`.

## Run locally

    .\run_dev.ps1          # Windows PowerShell
    ./run_dev.sh           # bash (Linux, macOS, Git Bash)

Both create `.venv`, install `requirements.txt` and start uvicorn on
`http://127.0.0.1:8317`. Interactive API docs: `http://127.0.0.1:8317/docs`
(development only).

By default the backend launches a real game server per lobby
(`DEADAIR_ALLOCATOR=local`) using the Godot binary in `../tools/godot`. To
exercise the API without Godot:

    $env:DEADAIR_ALLOCATOR = "fake"; .\run_dev.ps1
    DEADAIR_ALLOCATOR=fake ./run_dev.sh

Configuration is environment variables only; `.env.example` lists all of them.
A `backend/.env` file is read automatically (real environment variables win).

Local testing tip: rate limits are per IP, so several clients on one machine
share them (10 create/join/find per minute). Raise `DEADAIR_RATE_STRICT` and
`DEADAIR_RATE_GENERAL` while developing if you hit HTTP 429.

## Tests

    .venv\Scripts\python.exe -m pytest        # Windows
    .venv/bin/python -m pytest                # Linux / macOS

The suite uses the fake allocator and a temporary SQLite file; the local
allocator tests spawn a tiny Python stand-in (`tests/fake_game_server.py`)
instead of Godot. `tests/ticket_vector.json` is the join-ticket test vector
shared with the Godot side.

## Layout

    app/settings.py     all configuration, production safety check
    app/tickets.py      join tickets + player tokens (HMAC-SHA256)
    app/identity.py     IdentityProvider: guest (implemented), Steam / Epic (stubs)
    app/allocator.py    Allocator: local process / static fleet / fake
    app/services.py     lobby, join, matchmaking, heartbeat, end-of-session logic
    app/reaper.py       background cleanup of dead / stale / empty / old sessions
    app/ratelimit.py    in-memory sliding-window limiter
    app/deps.py         auth + rate-limit dependencies, shared app context
    app/routes/         HTTP endpoints (auth, lobbies, matchmaking, servers)
    app/models.py, db.py, schemas.py, main.py

## Important constraints

- Run exactly one worker process. The port pool, child-process handles, rate
  limiter and session lock are in memory.
- `DEADAIR_ENV=production` refuses to start with default or short secrets.
- Game-server logs go to `logs/<session_id>.log`.

API reference and ticket format: `../docs/BACKEND.md`.
Deployment and operations: `../docs/SERVER_ADMIN.md`.
