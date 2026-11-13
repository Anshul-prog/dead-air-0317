# Development Log

Short dated entries, newest first.

## 2026-11-13

- Full automated run: 32/34. `qa_lobby_full` failed on a race in the test (since fixed). `qa_listener_team` intermittent (BUG-007, Low, open).
- BUG-002 and BUG-003 (hostile input) fixed; verified by `qa_hostile_typeflood` and `qa_hostile_slots`.
- BUG-005 (navmesh doorways) fixed; `story_listener_*` pass.
- Full playthroughs pass: solo to Broadcast ending, two players to Silence ending.
- Windows client built; passes 5 automated cases. Linux server exported, not run.
- Screenshot checks: menus, lobby, settings, credits, yard, reception, admin corridor, one ending card.
- Early runs of several cases failed and passed on re-run (see `TEST_RESULTS.md`).
- Development interrupted repeatedly by account usage limits; resumed from saved state.
- From this date, sub-agents run on Opus / Sonnet / Haiku by task tier; the orchestrator stays on the premium model.

## 2026-11-12

- Parallel work: level and story, art, UI and online, QA.
- Early QA runs: `qa_hostile_typeflood` and `qa_hostile_slots` failed (BUG-002, BUG-003). `listener` failed 1 of 4 runs (BUG-004, timing).
- Online, co-op and noise cases were run during the day (see `TEST_RESULTS.md`).
