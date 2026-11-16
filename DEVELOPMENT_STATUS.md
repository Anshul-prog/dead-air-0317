# Development Status

_As of 2026-11-16. Only what is listed here has been verified. "Automated" means run by
`python tests/run_tests.py` (each case = real headless dedicated server + real headless
clients on loopback) or the backend pytest suite._

## Test results

| Item | Result |
|---|---|
| Latest full run, 47 cases (playtest-feedback milestone, 2026-11-16) | 45/47 passed |
| Failed in that run | `scare_tune` (test metric fixed; passes 2/2 since); `story_silence` (passed 3/3 in isolation; BUG-008). Both resolved afterwards |
| Backend unit tests (pytest) | 77 passed |

## Verified by automated runs

| Area | Cases |
|---|---|
| 1-4 clients join one dedicated server; lobby -> ready -> countdown -> match; movement replicates | `connect_1..4` |
| Server-derived noise: crouch 3.8 m, walk 6.5 m concrete / 8.1 m gravel, sprint 18.8 m, door 11 m, thrown distraction 23 m. Teleport, fake crouch, through-wall interaction and over-throw rejected | `noise` |
| The Listener: patrol -> listen -> investigate -> search -> return on a distraction; targets the noise, not the silent player; hunts and attacks a sprinter | `listener` |
| Listener investigates the noisy player in a team and retargets (intermittent) | `qa_listener_team` |
| Listener patrols full routes in zones 3, 4, 5 | `story_listener_*` |
| Downed crawl limit; revive 5.0 s, Medic 2.5 s; med kit; out-of-range refusal; bleed-out 75 s; third-down elimination; team wipe -> checkpoint rollback | `coop_revive_*`, `qa_wipe*` |
| Disconnect + reconnect restores slot, inventory, position; reconnect-window expiry; owner transfer; empty-lobby shutdown | `coop_revive_reconnect`, `qa_lifecycle_expiry`, `qa_lobby_*` |
| Hiding; interaction and pickup races; shared inventory; two-player power puzzle with Technician timing | `qa_hiding`, `qa_sync`, `qa_slice` |
| Solo playthrough to Broadcast ending; two-player playthrough to Silence ending; wrong frequency code; sync-panel timeout | `story_broadcast`, `story_silence`, `story_wrong_code`, `story_sync_timeout` |
| Content: 5 zones, about 20 rooms. Puzzles: auxiliary power, frequency 317, synchronized relay panels, final team decision | `story_*` |
| Online: FastAPI backend spawns a ticket-authenticated Godot server; 4 clients join by invitation code; 5th gets 409; invalid code 404; forged, expired, wrong-secret, missing and other-session tickets rejected; 403 for non-members in game; reconnect with fresh ticket; session cleanup; matchmaking | `online_flow`, `online_matchmaking` |
| Hostile input: RPC floods; malformed RPCs (sender disconnected after 500); unauthenticated socket flood (honest client joined in 0.1 s) | `qa_hostile*` |
| Soak: 4 clients, 180 s, 20 Hz snapshots, max gap 58 ms, server CPU avg 6.2 % of one core, RSS 118 -> 121 MB | `qa_soak` |
| Windows client build (`build/windows/DeadAir0317.exe`) used as both server and clients | `connect_4`, `noise`, `coop_revive_medic`, `story_broadcast`, `story_silence` |
| Collision: 108 solid props across five zones, plus solid generator, panels, lockers, terminals, consoles and item stands; built identically on server and clients; props on their own physics layer (block movement and thrown objects, not sound). Straight walks into a solid rejected; walks around succeed | `collision_entrance`, `collision_admin`, `collision_research`, `collision_signal`, `collision_chamber` |
| Jumping: Space, grounded only, server-validated (hover, fly, jump spam, downed jump refused). Landing noise 11.3 m on gravel vs crouch 3.8 m | `jump` (2 clients) |
| Objective HUD: chapter, objective, server-evaluated task checklist, optional tasks, completion banner, first-use hints, puzzle how-to lines, HUD scale/opacity. Four clients agree at 11 checkpoints | `hud_objectives` |
| Item models: every collectible and interactable is a procedural model; focus highlight; enlarged pickups with a faint glint | `docs/ITEM_VISUALS.md` (visual table) |
| Scares and difficulty: about 30 server-authored scares (environmental, jumpscare types A-E, staged encounters with the real Listener using real noise only); pacing (25 s minimum gap, one strong jumpscare per zone visit, none near the real Listener or downed/hidden players); fired scares kept across checkpoints; "reduce intense effects" setting; four-client synchronisation | `scare_sync`, `scare_forge`, `scare_listener_quiet`, `scare_listener_hidden`, `scare_listener_escalate`, `scare_tune` |
| Listener: smarter search, escalation on repeated noise, chapter scaling (investigation speed 2.76 m/s in zone 2, 3.36 m/s in zone 4) | `scare_listener_*`, `scare_tune` |
| Exported Windows build `build/windows/DeadAir0317.exe` (2026-11-16): 8/8 passed | `connect_4`, `collision_admin`, `coop_revive_medic`, `jump`, `hud_objectives`, `scare_sync`, `story_broadcast`, `story_silence` |

## Checked by screenshots only (not automated)

- Main menu, online menu, lobby, settings, credits, yard, reception, admin corridor
- Ending screen inside the real HUD: a Broadcast card, and the Silence ending 75 s in (credits with "Return to menu")
- Listener redesign: test-scene renders only (flashlight, dim, red backlight); not seen in the actual game

## Not done / not verified

- **Voice chat:** not implemented. Pings, quick messages and text events exist.
- **Audio:** never auditioned by a human; scare audio and new Listener sounds (joint, search, scrape) not heard in the game. No voice acting (procedural radio beds + subtitles).
- **Visuals:** procedural; large rooms are dark. Listener: limbs still thin tubes, head reads blade-like, thin silhouette at distance. Items: transmitter key reads like a tool; empty fuse bays plain; thrown bolt and decoy seen only on a reference sheet; pickup glint not seen in a dark room.
- **Frame rate:** not reliably measured. One probe reported 165 FPS; considered untrustworthy.
- **Ending screen:** the Return-to-menu button and automatic return were not exercised; intermediate cards were not all viewed.
- **Human play:** no human has played the current build by hand with keyboard and mouse. All gameplay verification is by scripted bots.
- **Scares and jumping:** scare effects never seen in the game; jump not tested near doorways, low ceilings or during encounters; four-player scare encounters tested for synchronisation only, not feel.
- **Network test:** only degrades client -> server movement packets.
- **Not visually checked:** lobby countdown display, settings opened from the pause menu, Settings "Game" tab.
- **Deployment:** see `DEPLOYMENT_STATUS.md`. Nothing deployed. Docker image and PostgreSQL never run. Linux server re-exported 2026-11-16, never run.
- **Identity (Steam / EOS):** stubs only.

## Bugs

| ID | Severity | Status | Summary |
|---|---|---|---|
| BUG-001 | High | Fixed | Server door colliders stayed closed after opening |
| BUG-002 | Medium | Fixed | Malformed RPCs bypassed the rate limiter |
| BUG-003 | High | Fixed | Unauthenticated connections could occupy every peer slot |
| BUG-004 | Low | Fixed | `listener` case intermittently failed (timing) |
| BUG-005 | High | Fixed | Navmesh did not connect rooms through doorways |
| BUG-006 | Medium | Fixed | `qa_lobby_full` roster race (test defect) |
| BUG-007 | Low | **Open** | `qa_listener_team` intermittent (4 of 5 runs pass) |
| BUG-008 | Low | **Open** | `story_silence` failed once in the 47-case run; passes 3/3 in isolation |

Details: `BUG_TRACKER.md`. Run results: `TEST_RESULTS.md`.

## Next steps

1. Human playtest with keyboard and mouse of the current build.
2. Check scare effects, scare audio and Listener animations and sounds in the real game.
3. Run the Linux server and the Docker image on a Linux host; run PostgreSQL.
4. Improve Listener limbs, head and silhouette; item visuals (transmitter key, fuse bays, pickup glint).
5. Measure performance on the target laptop.
6. Choose and integrate a voice provider, if wanted.
