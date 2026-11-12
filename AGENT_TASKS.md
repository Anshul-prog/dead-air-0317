# Agent Tasks

The orchestrator owns architecture, integration and final decisions. Every agent reads
`docs/TECHNICAL_ARCHITECTURE.md` (the compact project index) first, then only the files
named in its task. Reports are six lines: done / files / decisions / tests run / results /
remaining. The orchestrator verifies with `git diff --stat` and the test runner.

## Model routing (in force from 2026-11-13)

The agent tool accepts a per-agent model, so routing is real, not advisory.
The orchestrator session itself runs on the premium model and cannot switch, so it
keeps its own turns short and delegates.

| Tier | Model | Used for |
|---|---|---|
| Low | Haiku 5.5 | docs, status files, simple UI, config, running tests and recording results |
| Mid | Sonnet 5.5 / Opus 5.5 | gameplay systems, puzzles, test scenarios, set dressing, defect fixes, integration |
| Premium | Fable 5.2 | only: architecture changes, network/sync/race bugs, security, Listener AI logic, failures a mid-tier agent could not resolve |

Rules: start at the cheapest plausible tier; escalate one tier with a short problem brief
(files, expected, actual, errors, attempts); de-escalate afterwards. At most two agents
at once, each with a narrow file list. No agent is asked to "read the project". Agents
that were started on the premium model before this policy are **not resumed**; their
remaining work is re-issued to cheaper agents with a file-level brief.

## Work packages

| Package | Tier | Ownership | Status |
|---|---|---|---|
| Core runtime, networking, server, Listener AI | Premium (done) | `scripts/autoload`, `scripts/server`, `scripts/net`, `scripts/enemy/listener_ai.gd`, `scripts/world/facility.gd`, `scripts/client`, `scripts/player`, `scripts/ui/hud.gd`, `scripts/main.gd` | DONE, tested |
| Backend | done | `backend/**` | DONE — 77 pytest pass (re-run by orchestrator) |
| Audio | done | `tools/audio`, `assets/sounds`, `audio_manager.gd` | DONE — not judged by ear |
| Online UI + online tests | done | `scripts/ui/{online_menu,settings_menu,credits,ui_kit,main_menu,lobby_menu}.gd`, `tests/cases_online.py` | DONE — online_flow / online_matchmaking pass (re-run by orchestrator) |
| Zones 3–5, puzzles, endings, playthrough bots | Mid | `facility_map.gd`, `lore.gd`, `story_data.gd`, `story.gd`, new `scripts/interaction/*`, `story_*` scenarios, `tests/cases_story.py`, `docs/GAME_DESIGN.md` | Written; verification in progress |
| QA matrix | Mid for scenarios, Low for running/recording | `qa_*` scenarios, `tests/cases_qa.py`, `docs/TEST_PLAN.md`, `TEST_RESULTS.md`, `BUG_TRACKER.md` | Started (hostile, lobby); rest pending |
| Set dressing, materials, Listener visual, menu backdrop, ending screen | Mid | `scripts/world/facility_dressing.gd`, `facility_materials.gd`, `assets/shaders`, `listener_visual.gd`, `menu_backdrop.gd`, `ending_screen.gd` | Barely started |
| Docs / status upkeep | Low | root `*.md`, `docs/*.md` | Ongoing |
| Final exports, Docker image | Orchestrator (commands only) | `export_presets.cfg`, `build/` | Trial exports pass tests; final pending |
