# DEAD AIR: 03:17 — Technical Architecture

Godot 4.7.2 (typed GDScript, Forward+). One project produces three roles, chosen by
command-line user arguments (after `--`):

| Role | Launch | Notes |
|---|---|---|
| Dedicated server | `godot --headless --path . -- --server --port=24500 --session=<id>` | Needs `DEADAIR_TICKET_SECRET` env, or `--no-auth` (loopback only, dev). |
| Game client | `godot --path .` | Menus → lobby → match. |
| Test bot | `godot --headless --path . -- --bot=<scenario> --port=N` | Real protocol, scripted. |

Solo Practice = the client launches a private local dedicated server (`--solo --no-auth`)
and connects over loopback. There is **no** host/listen-server mode: one code path.

## Authority model

* The **server** owns: player validation, authoritative positions, noise events, The
  Listener, interactions, inventory, puzzles, objectives, checkpoints, downed/revive,
  endings. Clients send requests; nothing a client sends is trusted.
* **Movement** is client-predicted and server-validated: clients stream `c_move`
  (30 Hz, unreliable-ordered); the server checks a metres token-bucket (speed limit that
  tolerates bursts), walkable cell, and a wall/door raycast; rejects with a `teleport`
  correction. Footstep noise (gait + floor surface) is derived on the server from the
  validated motion — never from client flags.
* Server → clients: 20 Hz unreliable snapshots (players, Listener if within relevance
  range) + reliable state (`s_world_state`, `s_game_state`, `s_player_state`, `s_event`).
* `multiplayer.server_relay = false`: clients cannot message each other.

## Autoloads (`scripts/autoload/`)

| Name | Role |
|---|---|
| `Config` | Tunables (speeds, noise radii, co-op timings), enums `PState`, `Role`, collision layers, input map, `cmd_args()`. |
| `Settings` | Client settings (ConfigFile `user://settings.cfg`), applied live. |
| `AudioManager` | All audio. No-op on headless. See docs/AUDIO.md. |
| `GameState` | Shared team progression dict (items, flags, objective, found, checkpoint, ending). Server mutates, replicated whole. |
| `NoiseManager` | `emit_noise(pos, loudness, category, slot, surface)`, occlusion `attenuation()`, `perceived()`. Server-authoritative; clients mirror for audio/debug. |
| `Net` | ENet transport + **every RPC** (`c_*` client→server, `s_*` server→client). |

## Server (`scripts/server/`)

* `session.gd` `ServerSession` — auth (HMAC join tickets, `scripts/net/ticket.gd`), slots,
  lobby (roles, ready, owner, countdown), rate limiting, reconnect window, backend
  heartbeat, shutdown.
* `match.gd` `ServerMatch` — movement validation, actions (interact / throw / decoy /
  revive / ping / chat), holds (timed interactions), projectiles, downed + revive +
  elimination, team fail → checkpoint restore, checkpoints + disk saves, snapshots.
  Helper API used by interactables: `emit_noise`, `push_world(item)`, `mark_player(rec)`,
  `event_all`, `event_to`, `notify`, `subtitle`, `story_event`, `anyone_near`,
  `teleport`, `leave_hiding`, `make_checkpoint`, `finish(ending)`.
* `story.gd` `StoryDirector` — walks `StoryData.STEPS` (data in
  `scripts/objectives/story_data.gd`): condition → next objective + actions.
* `player_record.gd` `PlayerRecord` — authoritative per-player record (survives disconnects).
* `scripts/enemy/listener_ai.gd` `ListenerAI` — state machine DORMANT / PATROL / LISTEN /
  INVESTIGATE / SEARCH / HUNT / ATTACK / RETURN on a baked navmesh. Inputs: NoiseManager
  events and physical touch only.

## World (`scripts/world/`, `scripts/interaction/`)

* `facility_map.gd` `FacilityMap` — **pure data**: ASCII grid (2 m cells), `ROOMS`,
  `DOORS`, `OBJECTS`, `CHECKPOINTS`, `PATROLS`, `MARKERS`.
* `facility.gd` `Facility` — builds collision + navmesh + interactables on server and
  client, meshes/lights on clients. Grid queries: `surface_at`, `zone_at`,
  `room_name_at`, `is_walkable`, `spawn_point`, `patrol_points`, `marker`, `door_at`.
  Optional client-only `facility_dressing.gd` (`build(facility)`) adds props.
* `solid_props.gd` `SolidProps` — **pure data**: every solid floor-standing prop
  (`generate()`, wall-hugging, <= 0.6 m deep, never on door / object / spawn / patrol
  cells) plus `object_placement(o)` (pickup / readable stands moved against a wall,
  hiding spots facing the room). Facility builds their colliders on L_WORLD on both
  sides (server ray, navmesh, noise occlusion, client capsule agree); the dressing only
  renders `facility.solid_props`. Interactables add their own `add_solid_box()`.
  Interactables live under `Facility.nav_region` so the navmesh bake sees them.
* `interactable.gd` `Interactable` — base class. `state` (JSON-safe dict, replicated),
  `prompt(my)`, `hold_time(rec, arg)`, `can_interact(rec, m)`,
  `server_interact(rec, arg, m)`, `apply_state(instant)`. An object type `"foo"` in
  `FacilityMap.OBJECTS` resolves to `res://scripts/interaction/foo.gd` automatically.
* `lore.gd` `Lore` — documents, tapes, subtitle lines, item descriptions.

## Client (`scripts/client/`, `scripts/player/`, `scripts/ui/`)

* `scripts/main.gd` — the "app" (group `app`): `start_solo(continue)`,
  `join(host, port, ticket, code)`, `leave()`, signals `status`, `failed`.
* `client_game.gd` `ClientGame` — presentation of a match (facility, local player,
  avatars, Listener body, events → audio/HUD).
* `local_player.gd`, `avatar.gd`, `scripts/enemy/listener_visual.gd`.
* `backend_client.gd` `BackendClient` — REST wrapper for lobby/matchmaking.
* UI: `main_menu.gd`, `lobby_menu.gd`, `hud.gd` (+ optional `online_menu.gd`,
  `settings_menu.gd`, `credits.gd`, `ending_screen.gd`, `menu_backdrop.gd`).

## Backend (`backend/`)

FastAPI lobby / matchmaking / session allocation. See docs/BACKEND.md and
docs/SERVER_ADMIN.md. Issues short-lived HMAC join tickets; spawns one dedicated server
process per session; the game server heartbeats back.

## Testing

`python tests/run_tests.py [filter]` — each case starts a real headless server and N real
headless bot clients on loopback. Scenarios: `scripts/test/scenarios/*.gd` (extend
`BotScenario`); extra cases: `tests/cases_*.py`. Server dev flags: `--no-auth`,
`--start=<story step>`, `--listener-off`, `--debug-listener`, `--test-hooks`
(chat commands `/down`, `/checkpoint`, `/listener_here`), `--reconnect-window=`,
`--empty-timeout=`, `--countdown=`. Client dev flags: `--autosolo`, `--demo` (the client plays the first zones by itself through the real input pipeline; used with `--write-movie` for clips), `--connect=host:port`,
`--screenshot=<png> --shot-delay= --shot-pos=x,z --shot-yaw=`, `--debug` (F3 overlay).
