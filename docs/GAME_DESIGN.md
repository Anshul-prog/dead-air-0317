# DEAD AIR: 03:17 - Game Design (levels, puzzles, story)

Everything in this document is implemented and exercised by the automated
playthroughs in `tests/cases_story.py`. Data lives in
`scripts/world/facility_map.gd` (layout), `scripts/objectives/story_data.gd`
(objective chain, beats, endings) and `scripts/world/lore.gd` (text).

Premise: a 1-4 player team of researchers and emergency responders, led over the
radio by former station technician **Rowan Hale**, enters the sealed listening
station **Northline-9**. Rowan's sister **Mara**, a signal analyst, vanished there on
14 November 2013 at 03:17. Something blind still walks the station. It listens.

## 1. Map

One character = one 2 m x 2 m cell. Column = X, row = Z. `(col,row)` below.

```
          1111111111222222222233333333334444444444555555
01234567890123456789012345678901234567890123456789012345 67
 0 ..........................................................
 1 .XXXXXXX..................................................
 2 .XXXXXXX.............................JJJJJJJJJJJJJJJJJJJ..
 3 .XXXXXXX..............................g................H..
 4 .XXXXXXX......OOOOO.................FFFFF..BBBBBBB.WWW.H..
 5 .XXXXXXX......OOOOO...TTTT..........FFFFF..BBBBBBB.WWWiH..
 6 ....1.........OOOOO...TTTT..........FFFFF..BBBBBBB.WWW.H..
 7 .RRRRRR.......OOOOO...TTTT..........FFFFF..BBBBBBB.....H..
 8 .RRRRRR.SS......5......6..............f.......h........H..
 9 .RRRRRR2SS3EE4CCCCCCCCCCCCCbKKKKKKdHHHHHHHHHHHHHHHHHHHHH..
10 .RRRRRR.SS..........C.........K........j...............H..
11 ..a...........LLLLL.C.GGGGGG..K.....VVVVVVV.DDDDDDDDDD.H..
12 .AAA..........LLLLL7C.GGGGGG..K.....VVVVVVVkDDDDDDDDDD.H..
13 .AAA..........LLLLL.C.GGGGGG..K.....VVVVVVV.DDDDDDDDDDlH..
14 ....................8...9.....K.....VVVVVVV.DDDDDDDDDD.H..
15 ....................MMMMMMMMcKK........................m..
16 ..............................s........................N..
17 ..............................N........................N..
18 ..............................NNNNNNNNNNNNNNNNNNNNNNNNNN..
19 ..................................n......o.......p........
20 ................................UUUUUU.QQQQQQ.PPPPPP......
21 ................................UUUUUUtQQQQQQuPPPPPP......
22 ................................UUUUUU.QQQQQQ.PPPPPP......
23 .......................................QQQQQQ.............
24 ..........................................q...............
25 .......................................YYYYYYY............
26 .......................................YYYYYYY............
27 .......................................YYYYYYY............
28 ..........................................r...............
29 ....................................IIIIIIIIIIIII.........
30 ....................................IIIIIIIIIIIII.........
31 ....................................ZZZZZZZZZZZZZ.........
32 ....................................ZZZZZZZZZZZZZ.........
33 ....................................ZZZZZZZZZZZZZ.........
34 ....................................ZZZZZZZZZZZZZ.........
35 ....................................ZZZZZZZZZZZZZ.........
36 ....................................ZZZZZZZZZZZZZ.........
37 ..........................................................
```

Zones 1-2 (columns 0-35, rows 0-16) are unchanged from the vertical slice; the grid
was only padded to the right and extended downward. The new zones hang off the two
dead ends of corridor `K`: its east end (door `d`) and its south end (door `s`).

### Rooms (26)

| Key | Room | Zone | Floor | Height | Notes |
|---|---|---|---|---|---|
| X | Surface Yard | exterior | gravel | open | spawn |
| R | Reception | entrance | concrete | 3.2 | |
| A | Reception Office | entrance | rubber | 2.8 | access card |
| S | Security Checkpoint | entrance | concrete | 3.0 | |
| E | Maintenance Lift | entrance | metal | 2.6 | |
| C | Administration Corridor | admin | concrete | 3.0 | |
| O | Administration Offices | admin | rubber | 3.0 | fuse |
| T | Storage | admin | concrete | 3.0 | fuse |
| L | Electrical Room | admin | concrete | 3.0 | fuse panel |
| M | Maintenance Corridor | admin | grate | 2.6 | |
| G | Generator Room | admin | metal | 4.0 | generator |
| K | Restricted Maintenance Corridor | research | metal | 2.8 | link to zones 3 and 4 |
| H | Research Concourse | research | **metal (loud)** | 3.2 | direct spine: row 9 + east column 55 |
| J | Baffle Passage | research | **rubber (quiet)** | 2.6 | long way round, via the offices |
| F | Research Offices | research | rubber | 3.0 | laboratory key |
| B | Acoustic Testing Laboratory | research | rubber | 4.0 | Project HUSH |
| W | Observation Chamber | research | metal | 2.8 | archive lock release |
| V | Audio Archive | research | concrete | 3.4 | master recording, index card |
| D | Server Room | research | **grate (loudest)** | 3.0 | Mara's tape |
| N | Signal Corridor | signal | concrete | 3.0 | |
| U | Generator Monitoring Station | signal | concrete | 3.0 | transmitter breaker, relay panel A |
| Q | Transmission Control Room | signal | metal | 3.4 | logs, frequency console |
| P | Signal Processing Room | signal | rubber | 3.0 | relay panel B |
| Y | Main Relay Chamber | signal | grate | 5.0 | activation key |
| I | Observation Gallery | chamber | grate | 9.0 | entrance side of the hall |
| Z | Final Transmission Chamber | chamber | rubber | 9.0 | transmitter + two emergency consoles |

Floor loudness multipliers (server, `Config.surface_noise_mult`): rubber 0.6,
concrete 1.0, gravel 1.25, metal 1.3, grate 1.6.

### Doors

| Key | Cell | Door | Lock |
|---|---|---|---|
| 1 2 4 5 6 7 8 9 a | - | zones 1-2 | none |
| 3 | (10,9) | Checkpoint Gate | item `access_card` |
| b | (27,9) | Restricted Corridor | auxiliary power |
| c | (28,15) | Maintenance Bypass | auxiliary power |
| d | (34,9) | Research Wing Door | none |
| f | (38,8) | Research Offices | none |
| g | (38,3) | Baffle Passage Door (offices north) | none |
| h | (46,8) | Acoustic Laboratory | item `research_key` |
| i | (54,5) | Observation Chamber | none |
| j | (39,10) | Audio Archive | flag `archive_release` |
| k | (43,12) | Server Room (from archive) | none |
| l | (54,13) | Server Room Service Door | flag `archive_release` (opens a loop back to the east spine) |
| m | (55,15) | Signal Centre Bulkhead | flag `signal_access` (reel recovered + clue decoded) |
| s | (30,16) | Service Stair - **shortcut** K <-> Signal Corridor | flag `signal_access` |
| n o p | (34,19) (41,19) (49,19) | Monitoring / Transmission Control / Processing | none |
| t u | (38,21) (45,21) | link doors U-Q and Q-P (straight line between the relay panels) | none |
| q | (42,24) | Main Relay Chamber | flag `relay_synced` |
| r | (42,28) | Broadcast Chamber Blast Door | item `transmitter_key` |

Shortcuts: `c` (power) joins the generator loop to K; `s` joins K straight to the
signal corridor once zone 4 is reachable (admin <-> signal without re-crossing
zone 3); `l` turns the archive / server room dead end into a loop.

## 2. Objective chain

`StoryData.STEPS`, in order. "Checkpoint" = autosave + respawn point.

| # | id | Objective | Completes when | Then |
|---|---|---|---|---|
| 1 | enter | Get inside Northline-9 | a player is in zone entrance | checkpoint `reception` |
| 2 | card | Find a maintenance access card | item access_card | |
| 3 | gate | Open the security checkpoint gate | door 3 open | |
| 4 | descend | Take the lift into administration | zone admin | checkpoint `admin`, Listener wakes (route `admin`) |
| 5 | fuses | Seat two fuses in the electrical panel | flag fuses_installed | |
| 6 | generator | Restore auxiliary power | flag power | checkpoint `power`, route `admin_powered` |
| 7 | restricted | Enter the restricted corridor | zone research | |
| 8 | wing | Follow the corridor into the research wing | room Research Concourse | **checkpoint `research`**, lair + route `research` |
| 9 | labkey | Find the research laboratory key | item research_key | |
| 10 | lab | Unlock the acoustic testing laboratory | door h open | |
| 11 | hush | Find out what the laboratory was built for | read `doc_hush` | |
| 12 | archive | Release the archive lock, get inside | room Audio Archive | route `research_open` |
| 13 | master | Recover the master recording | item master_recording | **checkpoint `recording`**, a crash in the server room |
| 14 | clue | Work out the carrier frequency | read `doc_index` **or** play `tape_mara` | flag `signal_access` |
| 15 | to_signal | Go down to the Signal Control Centre | zone signal | **checkpoint `signal`**, lair + route `signal` |
| 16 | txpower | Restore transmitter power | flag transmitter_power | loud machine noise |
| 17 | logs | Read the original transmission logs | read `term_txlog` | |
| 18 | frequency | Set the carrier and throw the lock lever | flag frequency_set | **checkpoint `frequency`** |
| 19 | relay | Throw relay panels A and B together | flag relay_synced | route `signal_relay` |
| 20 | txkey | Take the transmitter activation key | item transmitter_key | |
| 21 | to_chamber | Unlock the final broadcast chamber | zone chamber | **checkpoint `chamber`**, lair + route `chamber`, Listener tuned up |
| 22 | arm | Arm the transmitter (key + reel) | flag transmitter_armed | loud machine noise |
| 23 | decide | BROADCAST or SILENCE | flag ending_chosen | ending sequence |

Steps that are already satisfied when they become current are skipped through
automatically, so a team that explores out of order is never blocked.
The main story never requires an optional collectible: `doc_hush`, `term_txlog`
and one of `doc_index` / `tape_mara` are the only mandatory reads.

## 3. Puzzles

All state is server-authoritative and replicated through `Interactable.state`.

1. **Auxiliary power** (zone 2, existing): two fuses -> fuse panel -> generator.
2. **Frequency calibration** (zone 4, Transmission Control): three dials
   `freq_dial_0..2` (each [E] press adds 1, wrapping 9 -> 0; `arg` 1 steps back) and
   the `freq_console` lock lever. Needs transmitter power. **Solution: 3 - 1 - 7**
   (the recurring 03:17). The lever prompt always shows the current reading.
   Wrong code: lever springs back, team notification, `puzzle_fail` sound, a 5.4 m
   noise - nothing else. Clue sources: archive index card `doc_index`, Mara's tape
   `tape_mara`, the transmission log (`CARRIER LOCK 3-1-7`), security terminal /
   incident report (03:17 everywhere). Hints from Rowan after 90 s, 180 s and
   270 s on the objective (progressively explicit; `--hint-delay=N` shortens this
   for tests). A Signal Analyst gets the receiver clue on first touching a dial.
3. **Synchronized relay panels** (zone 4): `sync_a` (Generator Monitoring, west
   wall) and `sync_b` (Signal Processing, east wall). Arm one: it stays armed for
   `Config.sync_panel_window` = 4 s; arm the other inside the window and both lock
   (flag `relay_synced`, opens the Main Relay Chamber). If only one living connected
   player exists when the first panel is armed the window is
   `Config.sync_panel_solo_window` = 25 s. The panels are 38 m apart on one
   straight line through the two link doors; the solo bot covers it in about 7 s
   including the second hold. Rowan hints after 120 s on the objective. Arm hold: 2.0 s (Technician 0.8 s). Both make noise.
   A lapsed panel resets with a notification and can be re-armed at once.
4. **Final decision** (zone 5): after the transmitter is armed (needs transmitter
   power + activation key + master recording; 4 s hold, Technician 2 s) the two
   emergency consoles go live: **BROADCAST** on the west wall (37,33) and
   **SILENCE** on the east wall (47,33), 20 m apart. A choice is a 5 s hold. With
   two or more living connected players a *different* player must hold the same
   console within 20 s to confirm; solo confirms alone. The first committed choice
   wins and locks both consoles.

Other interactions: `archive_release` lever in the Observation Chamber (flag
`archive_release`, 2 s hold, Technician 0.8 s); `tx_power` breaker in Generator
Monitoring (flag `transmitter_power`, 3 s hold, Technician 1.2 s, very loud).

## 4. Endings

Server-driven sequences in `StoryData.ENDINGS`, run by `StoryDirector.run_ending`;
both end with `s_event "ending" {ending}`.

* **Broadcast** - the transmitter state goes to `broadcast` (array lights up and
  spins on every client), reel 0317 goes out, the Listener is drawn to the mast by a
  loud machine noise (its touch range is set to 0: it can no longer attack), Mara's voice is heard on the reel, and
  the last line is an unknown voice answering: "...we hear you, Northline. Keep
  transmitting. We are almost there."
* **Silence** - the transmitter state goes to `destroyed` (array collapses,
  `array_destroy`), the Listener goes dormant, auxiliary power dies (flag `power`
  cleared: every powered light goes out, the generator stops), and Rowan notes that
  Mara's last recording went with the array.

## 5. Collectibles

Documents (7): `doc_decom` Reception (3,8); `doc_missing` Admin Offices (15,7);
`doc_notes` Okonkwo's personal notes, Research Offices (36,4); `doc_hush` Project
HUSH Initial Research Report, Laboratory (44,4); `doc_incident` Incident Report
03:17, Observation Chamber (53,4); `doc_index` Archive Index (frequency clue), Audio
Archive (37,11); `doc_relay_memo` two-person rule, Signal Processing (46,20).

Tapes (4): `tape_systemtest` Admin Offices (17,6); `tape_voices` night-shift report
of voices, Research Offices (36,7); `tape_evac` evacuation order, Laboratory (49,7);
`tape_mara` Mara's final entry (frequency clue), Server Room (50,11).

Terminals (4): `term_security` Security Checkpoint (8,8); `term_observation`
Observation Chamber (53,6); `term_txlog` original transmission logs, Transmission
Control (39,23); `term_gallery` Observation Gallery (36,29).

Key items: access_card (2,13); fuse x2 (25,5) (14,4); research_key (40,4);
master_recording (36,14); transmitter_key (45,26).

Supplies in the new zones: distractions at (40,6) (55,12) (45,14) (39,20) (47,30);
med kits at (49,4) (32,20); a decoy at (51,20).
Hiding spots in the new zones: offices (40,7), lab (43,7), concourse (50,9),
archive (42,14), server room (53,11), monitoring (37,22), processing (46,22), relay
chamber (39,27), gallery (48,29), chamber corners (36,36) (48,36).

Environmental beats (`StoryData.BEATS`, once each, on room entry):
Observation Chamber - Rowan notices the isolation-booth microphone and something
falls over in the lab (a real noise the Listener also hears); Server Room - a
voice repeating "same words, wrong order"; Main Relay Chamber - four badges hung on
the relay cage; Final Transmission Chamber - a whisper using Rowan's name.

## 6. Checkpoints

| id | Where | Set when |
|---|---|---|
| start | Surface Yard | match start |
| reception | Reception | entering the station |
| admin | Administration Corridor | leaving the lift |
| power | Generator Room | auxiliary power on |
| research | corridor K just before door `d` | entering zone 3 (Research Concourse) |
| recording | Audio Archive | master recording recovered |
| signal | Signal Corridor, east end | entering zone 4 |
| frequency | Transmission Control Room | carrier locked |
| chamber | Observation Gallery | entering zone 5 |

Spawn cells are kept off the patrol routes (the Listener attacks by touch).

## 7. The Listener

It never receives player positions; routes are fixed cell lists (`PATROLS`).

| Route | Used from | Waypoints |
|---|---|---|
| admin | step 4 | existing |
| admin_powered | step 6 | existing |
| research | step 8 | concourse (44,9) -> (55,9) -> (55,13) -> (55,4) -> baffle (47,2) -> offices (38,5) -> (41,9) -> observation (52,5) |
| research_open | step 12 | archive (41,12) -> server room (48,12) -> (55,13) -> (55,5) -> (46,2) -> (38,5) -> (41,9) -> lab (46,6) -> (53,9) |
| signal | step 15 | (42,18) -> monitoring (34,21) -> control (43,20) -> processing (49,21) -> (50,18) -> (46,18) -> (31,18) |
| signal_relay | step 19 | control (43,21) -> relay chamber (42,26) -> (49,21) -> (50,18) -> (34,18) -> (35,21) |
| chamber | step 21 | tight loop round the transmitter: (38,32) -> (46,32) -> (46,35) -> (42,35) -> (38,35) |

Lairs (respawn point after a team wipe): `listener_lair` (23,12), `lair_research`
(55,4), `lair_signal` (32,21), `lair_chamber` (42,36).
In the final chamber it is tuned up by the story (`listener_tune`):
hearing x1.3, hunt speed 5.6, patrol 1.9, investigate 3.0, slower alert decay.
The navmesh is baked with a 0.25 m agent radius so the 1.4 m doorways stay connected;
it ignores the noise of doors it opens itself. `--start=<step>` puts an awake Listener
at its current lair, as a checkpoint restore does. It only opens unlocked doors, so the lab and the archive are safe rooms until the
team unlocks them - after that they are on its route.

## 8. Role advantages actually implemented

* **Technician** - fuse install 1.2 s (others 3 s); archive release 0.8 s (2 s);
  transmitter breaker 1.2 s (3 s); relay panel arm 0.8 s (2 s); transmitter arm
  2 s (4 s); extra diagnostics text on the fuse panel.
* **Signal Analyst** - on first touching a frequency dial the portable receiver
  gives the code outright (private notification + subtitle).
* **Field Operative** - +2 distractions and one decoy (existing loadout).
* **Medic** - faster revive, stabilise, spare med kit (existing).

## 9. Test hooks

Server flags: `--start=<step id>` (any id from section 2), `--listener-off`,
`--debug-listener`, `--hint-delay=<seconds>`.
Cases (`python tests/run_tests.py story`): `story_broadcast`, `story_silence`,
`story_wrong_code`, `story_sync_timeout`, `story_listener_research`,
`story_listener_signal`, `story_listener_chamber`.
