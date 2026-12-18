# DEAD AIR: 03:17

*Some things don't see you. They hear you.*

An online co-operative (1–4 players) first-person survival-horror game for Windows, built with
**Godot 4.7.2** and typed **GDScript**. A response team enters **Northline-9**, an abandoned
underground listening station that has started transmitting again. Something inside is blind and
hunts by sound: every footstep, door and dropped object from *any* teammate can bring it to you.

| | |
|---|---|
| ![Surface yard](docs/screenshots/01-surface-yard.png) | ![The Listener in a doorway](docs/screenshots/02-listener-glimpse.png) |
| ![Red emergency corridor](docs/screenshots/03-red-corridor.png) | ![Server room](docs/screenshots/04-server-room.png) |

> Screenshots are real renders from the game. The Listener shot was triggered with a dev tool to
> capture it. Everything visual is generated procedurally in code (no third-party assets).

## Features

**Sound is the gameplay**
- A central `NoiseManager` turns player actions into noise events with a radius that depends on the
  action and the floor surface: crouch ≈ 3 m, walk ≈ 6–8 m, sprint ≈ 19 m, door ≈ 11 m, a thrown
  distraction ≈ 23 m. Walls and closed doors muffle noise.
- Throw distractions, crouch, hide in lockers, and use silence on purpose.

**The Listener (enemy AI)**
- Server-side state machine: dormant, patrol, listen, investigate, search, hunt, attack, return,
  on a baked navigation mesh.
- It only knows what it *hears* or *touches*. It never reads player positions and never teleports.
  Noises are scored by loudness and decay over time, repeated noise escalates it, and its search
  patterns vary. It gets faster and more alert chapter by chapter.

**Co-op**
- Dedicated authoritative server over ENet (clients send requests, the server validates).
- Up to four players, four optional roles (Technician, Signal Analyst, Field Operative, Medic),
  downed and revive, pings and quick messages, reconnect with the same slot and inventory.
- Solo Practice runs a private local server, so solo and online share one code path.
- Lobby backend (FastAPI): private lobbies with invite codes, matchmaking, short-lived signed join
  tickets, and one dedicated-server process per session.

**Content**
- Five zones, about 20 rooms, shared objectives with a persistent task checklist, four puzzles
  (auxiliary power, frequency code, two-player synchronised relay panels, final team decision) and
  **two endings** (Broadcast / Silence).
- Collectible documents, tapes and terminals that reveal the Project HUSH story.

**Atmosphere**
- About 30 server-authored scares (silhouettes, doors creaking open, lights dying behind you, radio
  voices, false alarms) with pacing rules, plus staged encounters that use real noise.
- 103 sounds synthesized by a Python script; procedural materials, shaders and models.

## Getting started

Requirements: [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) (standard build).
Clone the repository and open it with Godot, or run:

```bash
godot --path .                       # the game (menu -> Solo Practice works on its own)
```

**Play online on your own network** (no lobby service needed):

```bash
# host: start a dedicated server (development mode: no login, local network only)
godot --headless --path . -- --server --no-auth --lan --port=24500
# everyone (host included): Play Online > Advanced > Direct connect  <host-ip>:24500
```

For lobbies with invite codes, start the backend (`backend/run_dev.ps1` or `backend/run_dev.sh`) and
use **Play Online > Create Private Lobby**. See [docs/BACKEND.md](docs/BACKEND.md) and
[docs/SERVER_ADMIN.md](docs/SERVER_ADMIN.md).

### Controls

| Action | Key | Action | Key |
|---|---|---|---|
| Move | W A S D | Throw distraction | G |
| Sprint (loud) | Shift | Deploy decoy (Field Operative) | H |
| Crouch (quiet) | Ctrl | Ping | Q |
| Jump | Space | Quick message | hold C + 1–8 |
| Interact / hold to revive | E | Call for help (when down) | V |
| Flashlight | F | Journal | Tab |
| Pause | Esc | | |

### Exporting

Presets for a Windows client and a Linux dedicated server are in `export_presets.cfg`. Download the
matching export templates and place the release templates in `tools/export_templates/`
(`windows_release_x86_64.exe`, `linux_release.x86_64`), then:

```bash
godot --headless --path . --export-release "Windows Client" build/windows/DeadAir0317.exe
godot --headless --path . --export-release "Linux Server"  build/linux_server/deadair_server.x86_64
```

## Testing

Tests start a **real headless dedicated server and real headless bot clients** on loopback and
assert on the replicated state the clients actually receive:

```bash
python tests/run_tests.py             # all cases (long: each case takes 10 s to a few minutes)
python tests/run_tests.py listener    # filter by name
python -m pytest backend/tests        # backend unit tests (create backend/.venv first)
```

Set `GODOT_BIN` or put Godot in `tools/godot/`. About 47 cases cover connection, lobby rules, noise
radii, anti-cheat basics, the Listener's behaviour, revive, reconnect, collision, jumping, the HUD,
scares, hostile input, both endings, and the backend-spawned online flow. Results and known issues
are in [TEST_RESULTS.md](TEST_RESULTS.md) and [BUG_TRACKER.md](BUG_TRACKER.md).

## Project layout

```
scripts/autoload   Config, Settings, AudioManager, GameState, NoiseManager, Net (all RPCs)
scripts/server     session (auth, lobby, reconnect), match (simulation), story, scares
scripts/enemy      ListenerAI (server), ListenerVisual (client)
scripts/world      FacilityMap (data), Facility (builder), solid props, dressing, lore
scripts/interaction  Interactable base + doors, pickups, puzzles, hiding spots
scripts/client     ClientGame, BackendClient    scripts/player  LocalPlayer, Avatar
scripts/ui         menus, lobby, HUD, settings  scripts/test    bots + scenarios
backend/           FastAPI lobby / matchmaking / session allocation (+ Docker)
tools/audio        procedural sound generator   docs/           design and admin docs
```

Start with [docs/TECHNICAL_ARCHITECTURE.md](docs/TECHNICAL_ARCHITECTURE.md). More:
[GAME_DESIGN](docs/GAME_DESIGN.md), [HORROR_DESIGN](docs/HORROR_DESIGN.md),
[ART_DIRECTION](docs/ART_DIRECTION.md), [AUDIO](docs/AUDIO.md),
[ARCHITECTURE_DECISIONS](ARCHITECTURE_DECISIONS.md).

## Status and known limitations

This is a complete, playable game that has been verified mainly by automated bots and one human
playtester; treat it as an early build.

- No voice chat (pings, quick messages and text only).
- No voice acting: radio voices are procedural garble with subtitles.
- Audio has not been reviewed critically by ear.
- Visuals are procedural and simple; the Listener's limbs are thin and props are basic.
- Frame rate has not been measured on target hardware (aim: 60 FPS at 1080p on a mid-range laptop).
- Tested on one machine over loopback only. The Linux server build, Docker image and PostgreSQL
  have not been run. Nothing is publicly hosted.

## How it was made

The game, backend, tests and documentation were written with AI assistance: **Claude (Claude Code,
with sub-agents) wrote essentially all of the code and text**, directed by the project owner, who
set the design, ran playtests and supplied feedback. All audio, geometry, materials and shaders are
generated by code in this repository. No third-party game assets are used. See
[ASSET_LICENSES.md](ASSET_LICENSES.md) and [DEVELOPMENT_STATUS.md](DEVELOPMENT_STATUS.md).

## License

[MIT](LICENSE). Godot Engine is MIT-licensed; exported builds must include its license notices.
