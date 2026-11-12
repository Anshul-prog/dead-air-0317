# Project Roadmap

Phases follow the co-op directive (Part G). Status: DONE = built and verified by a run;
BUILT = implemented, verification pending; WIP; TODO.

| # | Phase | Acceptance | Status |
|---|---|---|---|
| 1 | Reassessment & architecture | Multiplayer-first architecture documented | DONE |
| 2 | Networking foundation | Four clients connect to one dedicated server | DONE (`connect_4`) |
| 3 | Lobby & session management | Four clients enter one session and start a match | DONE on a direct server; via backend-allocated servers: BUILT, end-to-end run pending (UI agent) |
| 4 | Co-operative gameplay | Shared objectives, interactions, inventory, roles, downed/revive, co-op puzzles | Slice BUILT (objectives, interactions, inventory, roles, downed/revive verified partly by `noise`/`listener`); sync-panel puzzle WIP; QA matrix pending |
| 5 | Shared enemy AI | The Listener reacts to noise from all players | Single-player loop DONE (`listener`); multi-player targeting tests pending (QA #11, #12) |
| 6 | Complete world & story | All five zones, puzzles, collectibles, both endings playable online | WIP (Level & Story agent) |
| 7 | Online infrastructure | Backend, allocation, supervisor, auth, reconnect, cleanup | Backend BUILT + unit-tested; integrated run pending; Docker image + Postgres not yet run |
| 8 | Independent QA & iteration | Full suite passes; no Critical/High open | WIP (QA agent) |
| 9 | Release preparation | Windows client, Linux server, backend package, docs; exported builds tested | TODO (templates downloading) |

## Milestones from the original spec, mapped

| Original milestone | Where it stands |
|---|---|
| M0 foundation, M1 movement prototype, M2 sound system, M3 Listener AI | DONE |
| M4 vertical slice (entrance → generator → restricted corridor) | Playable; dressing/polish WIP |
| M5 full facility & story, M6 final gameplay | WIP |
| M7 polish & optimisation | WIP (Art agent); performance numbers pending |
| M8 PC release build | TODO |
