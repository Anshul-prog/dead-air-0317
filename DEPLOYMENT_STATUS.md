# Deployment Status

_Last updated: 2026-11-12._

**Nothing is publicly deployed.** Everything below runs on the development machine over
loopback only.

| Item | State |
|---|---|
| Dedicated server (headless Godot, editor binary + `--path`) | Runs locally; used by the test-suite |
| Lobby / matchmaking backend | Runs locally (`backend/run_dev.ps1`, SQLite); unit tests reported passing |
| Backend spawning real game servers (local allocator) | Implemented; end-to-end run pending |
| Windows client export | Not built yet |
| Linux dedicated server export | Not built yet |
| `deadair-server` Docker image | Not built (needs the Linux export; Docker Desktop daemon was not running) |
| `docker compose` stack (backend + PostgreSQL + server image) | Files exist (`backend/docker-compose.yml`); not run |
| PostgreSQL | Not tested (SQLite only so far) |
| Public endpoint, TLS, domain | Not available — requires external infrastructure |

## External configuration still required for a public deployment

1. A Linux host (or several) with a public IP; open **UDP 24500–24599** (game) and
   **TCP 443** (API behind a TLS reverse proxy).
2. A domain + TLS certificate for the API; set the client's lobby service URL to it.
3. Real secrets via environment: `DEADAIR_TICKET_SECRET`, `DEADAIR_SERVER_API_KEY`
   (≥ 32 chars, different), `DEADAIR_ENV=production`, `DATABASE_URL` (PostgreSQL),
   `DEADAIR_PUBLIC_HOST`.
4. The exported Linux server binary / image available to the allocator
   (`DEADAIR_SERVER_CMD`).
5. Optional: platform identity (Steam / EOS) — adapter stubs exist, not implemented.

See `docs/SERVER_ADMIN.md` for the procedure.
