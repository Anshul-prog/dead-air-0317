# DEAD AIR: 03:17

*Some things don't see you. They hear you.*

Online co-operative (1–4 players) first-person survival horror for Windows, built with
Godot 4.7.2 and typed GDScript. A response team enters the abandoned listening station
Northline-9. Something inside is blind and hunts by sound — every footstep, door and
dropped object from **any** teammate can bring it to you.

> Status, test results and known defects are tracked honestly in
> `DEVELOPMENT_STATUS.md`, `TEST_RESULTS.md` and `BUG_TRACKER.md`. Nothing is publicly
> deployed; see `DEPLOYMENT_STATUS.md`.

## Run it (development)

Godot 4.7.2 lives in `tools/godot/` (git-ignored; download the official Windows build
there, or set `GODOT_BIN`).

```powershell
# Game client (menus, Solo Practice works with nothing else running)
tools\godot\Godot_v4.7.2-stable_win64.exe --path .

# Online play locally: 1) lobby backend  2) clients use Play Online
backend\run_dev.ps1

# A dedicated server by hand (no backend, loopback only, no authentication)
tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . -- --server --no-auth --port=24500
#   then in the client: Play Online > Advanced > Direct connect 127.0.0.1:24500
```

## Builds

| Build | Path | State |
|---|---|---|
| Windows client | `build/windows/DeadAir0317.exe` (+ `.pck`) | Exported; passed `connect_4`, `noise`, `coop_revive_medic`, `story_broadcast`, `story_silence` |
| Linux dedicated server | `build/linux_server/deadair_server.x86_64` (+ `.pck`) | Exported; not run yet |

## Controls

| Action | Key | Action | Key |
|---|---|---|---|
| Move | W A S D | Throw distraction | G |
| Sprint (loud) | Shift | Deploy decoy (Field Operative) | H |
| Crouch (quiet) | Ctrl | Ping location | Q |
| Interact / hold to revive | E | Quick message | hold C + 1–8 |
| Flashlight | F | Call for help (when down) | V |
| Journal / objectives | Tab | Pause / menu | Esc |

The thin bar at the bottom of the screen shows how far your movement carries.

## Tests

```powershell
python tests\run_tests.py            # real headless server + real headless clients
python tests\run_tests.py listener   # filter by name
backend\.venv\Scripts\python -m pytest backend\tests
```

## Layout

```
scripts/autoload   Config, Settings, AudioManager, GameState, NoiseManager, Net
scripts/server     session (auth, lobby, reconnect), match (simulation), story
scripts/enemy      ListenerAI (server), ListenerVisual (client)
scripts/world      FacilityMap (data), Facility (builder), materials, dressing, lore
scripts/interaction  Interactable base + doors, pickups, puzzles, hiding spots ...
scripts/client     ClientGame, BackendClient      scripts/player  LocalPlayer, Avatar
scripts/ui         menus, lobby, HUD, settings    scripts/test    bot + scenarios
backend/           FastAPI lobby / matchmaking / session allocation (+ Docker)
tools/audio        procedural sound generator     docs/           design + admin docs
```

Further reading: `docs/TECHNICAL_ARCHITECTURE.md`, `docs/GAME_DESIGN.md`,
`docs/BACKEND.md`, `docs/SERVER_ADMIN.md`, `docs/AUDIO.md`, `docs/CONTROLS.md`,
`docs/TROUBLESHOOTING.md`, `ARCHITECTURE_DECISIONS.md`, `ASSET_LICENSES.md`.
