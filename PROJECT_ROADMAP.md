# Project Roadmap

_As of 2026-11-16. Details and evidence: `DEVELOPMENT_STATUS.md`._

| # | Phase | Acceptance | Status |
|---|---|---|---|
| 1 | Reassessment & architecture | Multiplayer-first architecture | DONE |
| 2 | Networking foundation | Four clients connect to one dedicated server | DONE (`connect_4`) |
| 3 | Lobby & session management | Four clients enter one session and start a match; backend-allocated servers | DONE (`connect_4`, `online_flow`, `online_matchmaking`) |
| 4 | Co-operative gameplay | Objectives, interactions, inventory, roles, downed/revive, co-op puzzles | DONE (automated; collision, jumping and objective HUD added in playtest-feedback milestone) |
| 5 | Shared enemy AI | The Listener reacts to noise from all players | DONE (`listener`, `qa_listener_team` intermittent, BUG-007); redesign, smarter search and chapter scaling added (`scare_listener_*`, `scare_tune`) |
| 6 | Complete world & story | Five zones, puzzles, both endings playable online | DONE (automated; about 30 scares added; not played by a human) |
| 7 | Online infrastructure | Backend, allocation, auth, reconnect, cleanup | PARTIAL: works locally; not deployed; Docker image and PostgreSQL not verified |
| 8 | Independent QA & iteration | Suite passes; no Critical/High open | DONE: 45/47 in latest full run, both failures resolved since; no Critical/High open; BUG-007 and BUG-008 (Low) open |
| 9 | Release preparation | Windows client, Linux server, backend package, docs; exported builds tested | PARTIAL: Windows build passes 8 cases (2026-11-16); Linux build re-exported, never run; docs present |
| 10 | Playtest-feedback milestone (2026-11-14 to 2026-11-16) | Collision, jumping, objective HUD, item models, Listener redesign, scares and difficulty; verified by automated runs | AUTOMATED: implemented and verified by scripted runs; human playtest pending |

## Open items

- Human playtest (keyboard and mouse).
- Linux server and Docker image run on a Linux host.
- Performance measured on the target laptop.
- Listener limbs, head and silhouette; item visuals; scare effects and audio checked in the real game.
- Voice chat: not implemented.
- Public deployment: none (`DEPLOYMENT_STATUS.md`).
