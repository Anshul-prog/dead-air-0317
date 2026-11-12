# Architecture Decisions

Short records of the decisions that shape the project. Newest last.

## ADR-001 — Multiplayer from the first line, dedicated server only
The original single-player spec was superseded before any code existed, so the game was
built server-authoritative from the start. There is no listen-server / host mode:
`godot --headless -- --server` is the only simulation. **Solo Practice launches a private
local dedicated server process** and connects over loopback, so solo and online share one
code path and a player leaving can never end a session for others.

## ADR-002 — One Godot project, role chosen by command line
Server, client and test bot are the same project (`--server`, no args, `--bot=`). Shared
scripts (facility builder, interactables, data) run on both sides; `visual=false` on the
headless server skips meshes, lights and audio.

## ADR-003 — Manual replication through one `Net` autoload instead of MultiplayerSpawner/Synchronizer
All RPCs live on `/root/Net` (`c_*` requests, `s_*` state). The server sends 20 Hz
unreliable snapshots plus reliable state/events. Reasons: full control over validation,
rate limiting and relevance; trivial to audit the attack surface; bots can speak the
protocol without scenes. `server_relay` is off so clients never exchange packets.

## ADR-004 — Client-predicted, server-validated movement
Clients simulate their own CharacterBody3D and stream positions; the server validates
with a metres token bucket (speed), walkable-cell lookup and a wall/door ray, and corrects
on violation. Chosen over full input replay/reconciliation: far simpler, good feel, and
sufficient for co-op PvE. **Footstep noise is derived by the server** from validated
motion (measured speed + grid surface), so the central mechanic cannot be cheated by
flags.

## ADR-005 — The facility is generated from an ASCII grid
`FacilityMap` (2 m cells, room letters, door characters, object list) → identical
collision, navmesh and interactables on server and clients. Walls are solid cells, so
there are no thin-wall leaks and the server can answer "what surface / zone / room is
this position" with an array lookup. Navmesh is baked at match start from static
colliders (works headless).

## ADR-006 — Interactables: replicated `state` dict + server_interact / apply_state
Every usable object extends `Interactable`. The server validates range and line of
sight, runs `server_interact`, and replicates the small JSON-safe `state`; both sides run
`apply_state`. Checkpoints are a dump of all states + `GameState` + story index.

## ADR-007 — The Listener only hears and touches
`ListenerAI` subscribes to `NoiseManager.noise_emitted`. Its only other sense is a
1.25 m touch check with a wall ray. Targets are scored (perceived loudness × category
weight) and decay with a 6 s half-life, so a newer/louder noise wins and it never locks
onto one player. Occlusion is a stepped ray (walls ×0.62, closed doors ×0.8, max 3).

## ADR-008 — Team-shared key items, per-player consumables
Key items (card, fuses, keys, recording) live in `GameState` for the whole team so a
disconnect can never soft-lock progression. Distractions, decoys and med kits are
per-player and restored on reconnect.

## ADR-009 — Lobby lives on the game server; the backend allocates and authenticates
The FastAPI backend creates sessions, invitation codes and HMAC join tickets and spawns
one dedicated server process per session. Ready state, roles and countdown are real-time
RPCs on that server. Identity is behind an adapter (guest today; Steam/EOS stubs).

## ADR-010 — Procedural audio and visuals
All sounds are synthesized by `tools/audio/generate_audio.py`; all geometry, textures and
shaders are generated in code. No third-party assets → no licensing risk, tiny repo.
Trade-off: no recorded voice acting (radio-garble beds + subtitles).

## ADR-011 — Voice chat is not implemented
No voice SDK is available offline in this environment. Communication ships as pings,
quick messages and text events; a voice provider can be added behind its own interface
without touching gameplay networking. It is not claimed anywhere as working.

## ADR-012 — Engine and export templates live inside the workspace
The directive forbids writing outside the project, so the Godot editor binary
(`tools/godot/`) and export templates (`tools/export_templates/`) are downloaded there
(git-ignored) and exports use `custom_template` paths.
