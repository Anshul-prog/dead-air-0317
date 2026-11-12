# Agent Tasks

The orchestrator (lead session) owns architecture, the core runtime, integration and
final decisions. Sub-agents get an ownership list so two agents never edit the same file.

| Agent | Role | Ownership | Status |
|---|---|---|---|
| Orchestrator | Architect / PM + core gameplay, networking, AI | `project.godot`, `scripts/autoload/*` (except audio_manager), `scripts/server/*`, `scripts/net/*`, `scripts/enemy/listener_ai.gd`, `scripts/world/facility.gd`, `scripts/interaction/{interactable,door,pickup,readable,power_puzzle,hiding_spot}.gd`, `scripts/client/client_game.gd`, `scripts/player/*`, `scripts/ui/hud.gd`, `scripts/main.gd`, `scripts/test/bot.gd`, `tests/run_tests.py`, root docs | Core DONE and tested |
| Backend engineer | FastAPI lobby / matchmaking / allocation | `backend/**`, `docs/BACKEND.md`, `docs/SERVER_ADMIN.md` | DONE — reported 77 pytest passing; Docker build + Postgres + real Godot spawn not run by it |
| Audio engineer | Procedural audio + AudioManager | `tools/audio/**`, `assets/sounds/**`, `scripts/autoload/audio_manager.gd`, `default_bus_layout.tres`, `docs/AUDIO.md` | DONE — 103 sounds; verified numerically and by loading, not by ear |
| Level & Story engineer | Zones 3–5, puzzles 2–4, collectibles, endings, playthrough bots | `scripts/world/facility_map.gd`, `lore.gd`, `scripts/objectives/story_data.gd`, new `scripts/interaction/*`, `scripts/server/story.gd`, `story_*` scenarios, `tests/cases_story.py`, `docs/GAME_DESIGN.md` | RUNNING |
| Art & atmosphere engineer | Materials, dressing, exterior, Listener visual, menu backdrop, ending screens | `scripts/world/facility_dressing.gd`, `facility_materials.gd`, `scripts/world/props/**`, `assets/shaders/**`, `scripts/enemy/listener_visual.gd`, `scripts/ui/menu_backdrop.gd`, `ending_screen.gd`, `docs/ART_DIRECTION.md` | RUNNING |
| UI engineer | Online menu, settings, credits, lobby polish, online end-to-end test | `scripts/ui/{online_menu,settings_menu,credits,ui_kit,main_menu,lobby_menu}.gd`, `scripts/client/backend_client.gd`, `tests/cases_online.py`, `online_*` scenarios, `docs/CONTROLS.md`, `docs/TROUBLESHOOTING.md` | RUNNING |
| QA engineer (independent) | Test matrix, hostile input, soak, code review, bug tracker | `qa_*` scenarios, `tests/cases_qa.py`, `docs/TEST_PLAN.md`, `TEST_RESULTS.md`, `BUG_TRACKER.md` | RUNNING |

## Process

1. Agent delivers a report. 2. Orchestrator inspects the files and re-runs the relevant
tests. 3. Integrate / resolve conflicts. 4. Full regression (`python tests/run_tests.py`).
5. QA defects go back to the owning agent or are fixed by the orchestrator; re-test.

## Interruptions

Agents were stopped twice by the account usage limit and resumed from their saved
transcripts. Running four agents in parallel consumes the limit quickly.
