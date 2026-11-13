# Project Roadmap

_As of 2026-11-13. Details and evidence: `DEVELOPMENT_STATUS.md`._

| # | Phase | Acceptance | Status |
|---|---|---|---|
| 1 | Reassessment & architecture | Multiplayer-first architecture | DONE |
| 2 | Networking foundation | Four clients connect to one dedicated server | DONE (`connect_4`) |
| 3 | Lobby & session management | Four clients enter one session and start a match; backend-allocated servers | DONE (`connect_4`, `online_flow`, `online_matchmaking`) |
| 4 | Co-operative gameplay | Objectives, interactions, inventory, roles, downed/revive, co-op puzzles | DONE (automated) |
| 5 | Shared enemy AI | The Listener reacts to noise from all players | DONE (`listener`, `qa_listener_team` intermittent, BUG-007) |
| 6 | Complete world & story | Five zones, puzzles, both endings playable online | DONE (automated; not played by a human) |
| 7 | Online infrastructure | Backend, allocation, auth, reconnect, cleanup | PARTIAL: works locally; not deployed; Docker image and PostgreSQL not verified |
| 8 | Independent QA & iteration | Suite passes; no Critical/High open | DONE: 32/34 in latest full run; no Critical/High open; BUG-007 (Low) open |
| 9 | Release preparation | Windows client, Linux server, backend package, docs; exported builds tested | PARTIAL: Windows build tested; Linux build not run; docs present |

## Open items

- Human playtest (keyboard and mouse).
- Linux server and Docker image run on a Linux host.
- Performance measured on the target laptop.
- Listener shader applied; props improved.
- Voice chat: not implemented.
- Public deployment: none (`DEPLOYMENT_STATUS.md`).
