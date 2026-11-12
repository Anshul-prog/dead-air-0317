# Development Status

_Last updated: 2026-11-12 (orchestrator). This file states what is actually true; "verified"
means it was run, not read._

## Verified working (automated, `python tests/run_tests.py`, 6/6 on 2026-11-12)

| Area | Evidence |
|---|---|
| Dedicated headless server boots, listens, runs the match | `connect_*` |
| 1, 2, 3 and 4 clients join one server, lobby → ready → countdown → match, positions replicate | `connect_1..4` |
| Server-derived noise: crouch 3.8 m < walk 8.1 m (gravel) / 6.5 m (concrete) < sprint 18.8 m; door 11 m; thrown distraction 23 m | `noise` |
| Anti-cheat basics: teleport rejected + corrected, fake crouch flag ignored, interaction through walls / at range ignored, cannot throw more than carried | `noise` |
| The Listener: PATROL → LISTEN → INVESTIGATE → SEARCH → RETURN → PATROL on a thrown distraction; targets the impact, not the silent player; HUNT + ATTACK on a sprinting player | `listener` |
| Downed → (solo) team fail → checkpoint restore | `listener` |
| Graphical client: main menu, Solo Practice (spawns local server), facility renders | screenshots, manual |
| Backend API (lobbies, codes, tickets, matchmaking, reaper, rate limits) | backend agent: `77 passed` (pytest) — not yet re-run by the orchestrator |
| Audio assets + AudioManager load without errors | audio agent report + client runs without script errors; **not judged by ear** |

## In progress (agents running)

| Work | Owner | State |
|---|---|---|
| Zones 3–5, frequency / sync-panel / final-decision puzzles, collectibles, both endings, full-game bot playthroughs | Level & Story agent | running |
| Materials, set dressing, exterior, Listener model polish, menu backdrop, ending screens | Art agent | running |
| Online menu, settings, credits, lobby polish, backend-integrated online test | UI agent | running |
| 24-item multiplayer test matrix, hostile-input tests, soak, code review, bug tracker | QA agent | running |
| Windows client + Linux server export | Orchestrator | templates downloading |

## Not done / not verified yet

* Zones 3–5 and both endings (in progress) — the game currently ends at the restricted corridor.
* Revive, reconnect, hiding, sync between 4 clients under loss/latency: implemented, **not yet tested** (QA matrix).
* Online flow through the real backend with spawned servers: implemented on both sides, **not yet run end to end**.
* Settings / online / credits screens: in progress. Pause menu, journal, document viewer exist but are only lightly exercised.
* Exported builds: not produced yet.
* Voice chat: not implemented (see ADR-011). Pings + quick messages exist.
* Public deployment: none (see DEPLOYMENT_STATUS.md).
* Audio has not been auditioned by a human; no voice acting (procedural radio beds + subtitles).

## Next concrete actions (if this session is interrupted)

1. Resume any stopped agent with SendMessage (ids are in the session); read its report; inspect its files.
2. `python tests/run_tests.py` — everything must pass after integrating each agent's work.
3. Apply QA's open Critical/High defects from `BUG_TRACKER.md`, re-run, repeat.
4. Write `export_presets.cfg` using `tools/export_templates/*` as custom templates; export
   `build/windows/DeadAir0317.exe` and `build/linux_server/deadair_server.x86_64`; run the
   test-suite against the exported Windows binary (`GODOT_BIN=build/windows/DeadAir0317.console.exe`
   needs the runner to drop `--path`; add a `--exported` switch).
5. Build the `deadair-server` Docker image from the Linux export and run the compose stack if Docker Desktop is running.
6. Update this file, `PROJECT_ROADMAP.md`, `AGENT_TASKS.md`, `DEPLOYMENT_STATUS.md`.
