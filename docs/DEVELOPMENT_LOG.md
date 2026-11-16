# Development Log

Short dated entries, newest first.

## 2026-11-16

- Playtest-feedback milestone (2026-11-14 to 2026-11-16) implemented and verified by automated runs (real headless servers and clients).
- Added: 108 solid props across five zones plus solid fixtures (props on a physics layer that blocks movement, not sound); Space jump (grounded only, server-validated); persistent objective HUD with server-evaluated tasks; procedural item models; Listener redesign; about 30 server-authored scares with pacing rules and a "reduce intense effects" setting; smarter Listener search and chapter scaling. Design: `docs/HORROR_DESIGN.md`; item visuals: `docs/ITEM_VISUALS.md`.
- Fixed: solo verifies it reached its own server; test saves go to `tests/logs/saves`, online sessions delete their save at shutdown; furniture no longer muffles sound.
- Full run, 47 cases: 45/47. `scare_tune` failed; test metric fixed, passes 2/2. `story_silence` failed; passes 3/3 in isolation; logged as BUG-008 (Low, open).
- Exported Windows build `build/windows/DeadAir0317.exe` passed 8/8. Linux server re-exported; never run.
- Not verified: no human has played the build. Scares, scare audio, Listener animations and sounds were checked only in test scenes. Audio not auditioned.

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
