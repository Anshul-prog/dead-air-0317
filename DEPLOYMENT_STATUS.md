# Deployment Status

_As of 2026-11-13. Nothing is publicly deployed: no domain, TLS or cloud host._

| Item | State |
|---|---|
| Dedicated server (headless Godot) | Runs on loopback; used by the test suite |
| Lobby / matchmaking backend (SQLite) | Runs locally; spawns real Godot servers (`online_flow`); 77 unit tests pass |
| Windows client `build/windows/DeadAir0317.exe` (+ `.pck`) | Built; passed `connect_4`, `noise`, `coop_revive_medic`, `story_broadcast`, `story_silence` as server and clients |
| Linux server `build/linux_server/deadair_server.x86_64` (+ `.pck`) | Exported; **not run** (no Linux or Docker available) |
| `deadair-server` Docker image (`deploy/server.Dockerfile`) | **Never built or run**; Docker daemon was not running |
| `backend/docker-compose.yml` | **Never built or run** |
| PostgreSQL | **Never tested**; SQLite only |
| Public endpoint, domain, TLS | None |
| Steam / EOS identity | Stubs only |

## Still required for a public deployment

- A Linux host with a public IP.
- A domain and TLS for the API.
- PostgreSQL in place of SQLite.
- The Linux server run and packaged as the image.
- Platform identity (Steam / EOS), if wanted.

Procedure: `docs/SERVER_ADMIN.md`.
