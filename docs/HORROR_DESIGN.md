# DEAD AIR: 03:17 - Horror design (scares, tension, Listener difficulty)

Playtest feedback: "the horror does not create enough fear". The answer has three parts:
authored scares that make the facility unsafe even when The Listener is elsewhere, a Listener
that is smarter and grows more dangerous chapter by chapter, and staged encounters that use
the real monster - all without breaking the fairness contract.

Code: `scripts/objectives/scare_data.gd` (data), `scripts/server/scares.gd` (ScareDirector,
server), `scripts/client/scare_fx.gd` (ScareFx, client rendering), `scripts/enemy/listener_ai.gd`.
Tests: `tests/cases_scares.py` (`python tests/run_tests.py scare`).

## 1. Authority

* The server's **ScareDirector** decides every scare from authoritative state (rooms, items,
  flags, objective, chapter time, player states, Listener state) on a 0.5 s poll and sends a
  `scare` event: `event_all` (scope `all`: everyone, same id / kind / world position, same
  order) or `event_to` (scope `player`: only the triggering player). Payload: `id, kind, pos,
  pos2?, params, strong, srv_ms` (+ `room`, `text`, `slot`).
* Clients only render (`ScareFx.play`). There is **no** client->server scare RPC
  (`scare_forge` asserts the RPC list in `net.gd` is unchanged and that forged interacts /
  chat / a forged `s_event` produce nothing).
* Phantom scares (sounds, figures, lights, props) register **no** NoiseManager event - The
  Listener cannot hear them. Two kinds touch the real world: `door_creak` opens a real closed,
  unlocked door via `Door.force_open` (normal door noise; The Listener may come), `lure` emits a
  real world noise at an authored cell. Nothing ever closes or locks a door. `door_slam` is a
  phantom slam + the closed leaf shuddering (no state change).
* Fired ids are saved in the checkpoint (`"scares"` next to `"story"`), written through on
  every fire, and unioned on restore - a team wipe never replays a scare.
* Dev flag `--no-scares` (server) switches the director off for Listener-only measurements.

## 2. Pacing rules (ScareDirector constants)

| Rule | Value |
|---|---|
| Global minimum gap between any two scares | 25 s |
| Strong jumpscare (sting + sudden visual) | max 1 per zone (chapter) visit, never two within 120 s, needs 12 s of calm first |
| Nothing identical twice in a row | the same `kind` never fires back to back |
| Cooldown per class | object 40, audio 35, visual 45, whisper 60, light 70, door 80, threat 60, lure 100 s |
| Tension (0..1) | + noise events (sprint .03, land .05, door .06, drop/distraction .1, machine .12, call/downed .15-.2), + Listener near players (0.12/s under 10 m, 0.05/s under 18 m while it investigates), = 0.9 while it hunts/attacks, + 0.25 after a scare (0.4 strong); decays 0.025/s |
| High tension suppresses scares | none fire at tension >= 0.5 (the real monster is the scare); prolonged calm (< 0.2) makes strong ones eligible |
| Never | for or within 20 m of a downed player, for a hidden player, during ATTACK, within 4 s of a checkpoint restore, while anyone is in a timed puzzle hold, during an ending |
| Lure noises | never within 5 m of a living player; only when The Listener (where it is now) would really hear it, otherwise the authored fallback phantom plays |
| Door creak | only with nobody within 4 m of the door; opens 1.4 s after the creak |

Jumpscare types: A = glimpse / silhouette (+ sting when the player looks at it), B = impact /
radio in silence, C = door slam / object move / lights out, D = a real Listener appearance
(lure), E = false threat (steam, falling tile, sparking cable) that explains a noise.

## 3. Tension curve per zone

Each zone runs exploration -> disturbance -> distant presence -> lull -> environmental scare
-> close encounter -> lull -> harder encounter; the min gap and cooldowns enforce the lulls.

| Zone | Curve (in authored order) |
|---|---|
| 1 Reception | chair scrape (disturbance) -> close whisper in the office -> monitor "03:17" -> phantom steps from the lift -> radio burst -> **glimpse** across reception seen through the security door -> reception lights die behind them at the lift |
| 2 Administration | far impact in Storage -> **silhouette** at the corridor end -> storage lights out -> generator door creaks open -> falling ceiling tile (explains a noise) -> radio -> real Listener drawn through Storage (slow patrol next door) -> split-team junction noise -> breath on the neck when alone |
| 3 Research | lights die one by one down the concourse -> real Listener standing in the wing doorway behind them -> "DON'T ANSWER" monitor -> **real Listener behind the observation glass** (lab, linger 9 s) -> close search in the offices next to the lab -> archive radio -> server-room door slam after the reel -> steam vent -> baffle-passage whisper -> split-team concourse noise |
| 4 Signal | **real Listener standing at the far end of the signal corridor** -> corridor lights out -> phantom steps above the monitoring station -> radio "stop breathing so loud" -> log monitor -> sparking cable -> control door creaks open -> swinging lamp in the relay cage -> relay split noise (team) -> **chase**: two crashes in the corridor above the control room, it commits and runs there -> breath when alone |
| 5 Chamber | gallery lights go out one by one -> glimpse across the chamber floor -> radio "it is standing where you left it" -> **arming the transmitter: the chamber goes dark as the real Listener comes** |

## 4. Scare list

Scope `all` unless marked (P) = player. **Bold** = strong.

| id | zone | kind | trigger |
|---|---|---|---|
| z1_chair | entrance | object_move (chair) | room Reception, 6 s into the chapter |
| z1_whisper (P) | entrance | whisper_close | room Reception Office |
| z1_monitor | entrance | monitor "03:17" | room Security Checkpoint |
| z1_steps | entrance | footsteps (lift -> security) | has access card and in Reception, 20 s |
| z1_radio | entrance | radio | objective gate, in Security Checkpoint |
| **z1_glimpse** | entrance | glimpse | objective descend, in Security Checkpoint |
| z1_lights | entrance | lights_out Reception (flickers back) | room Maintenance Lift |
| z2_impact | admin | impact (Storage) | room Administration Corridor, 20 s |
| **z2_silhouette** | admin | silhouette (corridor end) | objective fuses, in the corridor, 45 s |
| z2_lights | admin | lights_out Storage | room Storage |
| z2_creak | admin | door_creak door_9 | room Electrical Room, 50 s |
| z2_tile | admin | false_threat tile | flag fuses_installed |
| z2_radio | admin | radio | room Generator Room |
| z2_patrol | admin | lure (drop in Storage, linger 3; fallback footsteps) | objective generator, in Electrical Room or corridor |
| z2_split | admin | lure (machine at the junction; fallback impact) | 2+ players, one in the Offices AND one in the Electrical Room |
| z2_breath (P) | admin | breath_on_neck | zone admin, no teammate within 14 m (2+ players) |
| z3_lights | research | light_follow concourse | room Research Concourse, 12 s |
| z3_doorway | research | lure (wing door, linger 7; fallback silhouette) | objective lab, in Research Offices or Lab |
| z3_monitor | research | monitor "DON'T ANSWER" | room Observation Chamber |
| **z3_glass** | research | lure (lab, linger 9; fallback silhouette behind the glass) | flag archive_release |
| z3_close | research | lure (offices, linger 2; fallback footsteps) | objective hush, in the Lab, 20 s |
| z3_radio | research | radio | room Audio Archive |
| z3_slam | research | door_slam door_k | item master_recording |
| z3_steam | research | false_threat steam | room Server Room |
| z3_whisper (P) | research | whisper_close | room Baffle Passage |
| z3_split | research | lure (concourse; fallback impact) | 2+ players, one in Observation Chamber AND one in Archive / Server Room |
| **z4_far** | signal | lure (corridor west end, linger 7; fallback silhouette) | room Signal Corridor, 15 s |
| z4_lights | signal | lights_out Signal Corridor | objective txpower, in Monitoring Station, 10 s |
| z4_steps | signal | footsteps (corridor) | flag transmitter_power, in Monitoring Station |
| z4_radio | signal | radio | room Transmission Control Room |
| z4_monitor | signal | monitor "03:17" | found term_txlog |
| z4_chase | signal | lure x2 (repeat -> HUNT; fallback running footsteps) | objective frequency, in Transmission Control, 60 s |
| z4_cable | signal | false_threat cable | room Signal Processing Room |
| z4_creak | signal | door_creak door_o | room Signal Processing Room, 25 s |
| z4_lamp | signal | object_move (lamp) | room Main Relay Chamber |
| z4_relay | signal | lure (control room; fallback impact) | 2+ players, objective relay, one in Monitoring AND one in Processing |
| z4_breath (P) | signal | breath_on_neck | zone signal, no teammate within 16 m (2+ players) |
| z5_lights | chamber | light_follow gallery | room Observation Gallery, 5 s |
| z5_glimpse | chamber | glimpse | room Observation Gallery, 35 s |
| z5_radio | chamber | radio | room Final Transmission Chamber |
| **z5_final** | chamber | lights_out + impact | flag transmitter_armed |

Team danger (2+ players only; never required, solo stays completable): z2_split, z3_split,
z4_relay (noise lands between the two halves of the team), z2_breath / z4_breath (alone).

## 5. Listener difficulty

New behaviour (all chapters): repeated-noise escalation (alertness gain x(1 + escalation x
(n-1)), footsteps count half, capped x2.0, window 8 s); a second noise within 5 m of the spot it
is searching sends it straight to HUNT; further noises while it is frozen in LISTEN only shorten
the pause; smart search around the LAST HEARD position (nearest 1-2 hiding spots within 6 m - it
walks up and listens 2-3.5 s - then spiral / room sweep / doorway camp, never the same pattern
twice in a row, kept inside the room of the noise, a dead end when alertness >= 0.4, one revisit
of an earlier unresolved spot within 6-18 m); distraction memory (two fruitless distraction
searches within 40 s -> the next distraction sends it to the most recent footstep / door /
pickup sound it actually perceived, at least 4 m from the impact); `linger_time` export and
`linger()`, plus per-noise `extra.linger` for staged encounters.

| Chapter | hearing | investigate | search | hunt | patrol | alert decay | escalation | search pts |
|---|---|---|---|---|---|---|---|---|
| 1-2 Reception / Admin (defaults) | 1.0 | 2.7 | 1.9 | 5.0 | 1.5 | 0.035 | 0.45 | 3 |
| 3 Research (`wing`) | 1.1 | 2.85 | 2.0 | 5.2 | 1.5 | 0.031 | 0.5 | 3 |
| 4 Signal (`to_signal`) | 1.2 | 3.0 | 2.15 | 5.4 | 1.5 | 0.028 | 0.55 | 4 |
| 5 Chamber (`to_chamber`) | 1.3 | 3.1 | 2.15 | 5.6 | 1.9 | 0.025 | 0.6 | 4 |

Measured (`scare_tune`, same 8 m impact distance): zone 2 tuning ~3.8-3.9 s, zone 4 ~3.6 s.
Repeated noise (`scare_listener_escalate`): one impact never reached HUNT in 20 s, three
impacts 1.2 s apart reached HUNT in ~2.6 s.

Zone 4 patrol speed stays 1.5: at 1.7 the Listener reproducibly ended a path corner in the
Generator Monitoring Station (~cell 35,21) where the agent could plan no further path and stood
still for 25-30 s (`story_listener_signal`). `_settle()` (re-seat on the navmesh, <= 0.6 m) was
added but did not cure that case - a navmesh issue worth a separate look.

## 6. Fairness rules that still hold

* The Listener's inputs are NoiseManager events and touch. It never reads player positions;
  the search uses only the facility layout (rooms, doorways, dead ends, hiding-spot locations)
  and positions of noises it perceived.
* It walks the navmesh, never teleports; scares never move it - a lure is an ordinary world
  noise it may or may not hear.
* A hidden player silent for 4 s is never touched, even when it stands at the locker
  (`scare_listener_hidden`: it checked the locker at 1.07 m and left).
* A silent, motionless player is not targeted while others make noise
  (`scare_listener_quiet`: target never nearer than ~19 m in 60 s).
* Lure noises never land within 5 m of a player; no scare fires near a downed player.
* Scares never lock or close anything; story playthroughs run with them active.

## 7. Settings, audio

`reduce_intense_effects` (Settings > Game, default off): stings 6 dB quieter, lights dim to 25 %
instead of cutting, silhouettes fade instead of stepping away, glimpses cross slower. There are
no full-screen flashes, camera jolts or strobes in either mode.

New sounds (`tools/audio/generate_audio.py --only scare_`, all peak -3.7 dBFS, whispers -6):
scare_sting_1..3, scare_impact_far_1..2, scare_door_slam, scare_chair_scrape, scare_steam,
scare_whisper_close_1..2, scare_radio_burst_1..3, scare_tile_drop, scare_lamp_creak. Played at
volume_db <= 0. **Nobody has listened to them yet** - levels and character need an ear check.
