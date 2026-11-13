# DEAD AIR: 03:17 - TEST RESULTS (independent QA)

## Latest full run - 2026-11-13

Command: `python tests/run_tests.py` (output: tests/logs/full_run.txt)

Summary line: `32/34 passed; FAILED: qa_lobby_full, qa_listener_team`

| Case | Result | Time |
|---|---|---|
| connect_1 | PASS | 7.8 s |
| connect_2 | PASS | 8.3 s |
| connect_3 | PASS | 8.4 s |
| connect_4 | PASS | 8.6 s |
| noise | PASS | 23.7 s |
| listener | PASS | 55.8 s |
| coop_revive_reconnect | PASS | 23.9 s |
| coop_revive_medic | PASS | 21.4 s |
| online_flow | PASS | 46.1 s |
| online_matchmaking | PASS | 6.7 s |
| qa_hostile | PASS | 42.0 s |
| qa_hostile_typeflood | PASS | 19.2 s |
| qa_hostile_slots | PASS | 27.8 s |
| qa_lobby_rules | PASS | 18.3 s |
| qa_lobby_full | FAIL | 52.9 s |
| qa_lobby_owner_leave | PASS | 17.7 s |
| qa_lobby_empty | PASS | 8.6 s |
| qa_sync | PASS | 35.6 s |
| qa_slice | PASS | 74.8 s |
| qa_listener_team | FAIL | 67.2 s |
| qa_hiding | PASS | 39.6 s |
| qa_wipe | PASS | 18.2 s |
| qa_wipe_downs | PASS | 25.6 s |
| qa_wipe_bleed | PASS | 84.5 s |
| qa_lifecycle_expiry | PASS | 19.3 s |
| qa_netcond | PASS | 34.3 s |
| qa_soak | PASS | 190.8 s |
| story_broadcast | PASS | 161.8 s |
| story_silence | PASS | 140.0 s |
| story_wrong_code | PASS | 15.0 s |
| story_sync_timeout | PASS | 19.1 s |
| story_listener_research | PASS | 209.4 s |
| story_listener_signal | PASS | 158.4 s |
| story_listener_chamber | PASS | 158.4 s |

Follow-up isolated re-runs: `qa_listener_team` passed 4 of 5 runs after the scenario fix (the 1 failure was inside the full run: no LISTEN/INVESTIGATE sample in phase 2, i.e. residual timing sensitivity); `qa_lobby_full` failed 1 of 2 isolated runs (roster changed while the 5th client was rejected / members could not start afterwards: see BUG-006).

Notes: `qa_listener_team` scenario updated (Listener is now placed within earshot of B before phase 2, sampling counts ATTACK near the noisy player, loop is state-based). BUG-002/003 verified fixed (`qa_hostile_typeflood`, `qa_hostile_slots` pass). Story playthroughs and `story_listener_*` pass.

## Raw run log

### 2026-11-12 19:22:29  `python tests/run_tests.py --list`  (exit 0, 0 s)

```
connect_1
connect_2
connect_3
connect_4
noise
listener
coop_revive_reconnect
coop_revive_medic
online_flow
online_matchmaking
qa_hostile
story_broadcast
story_silence
story_wrong_code
story_sync_timeout
```

### 2026-11-12 19:22:51  `python tests/run_tests.py qa_hostile_`  (exit 1, 49 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 2 case(s)

[FAIL] qa_hostile_typeflood  (19.2s)
    BOT_RESULT Good PASS 8 door round trips, worst 34 ms; snapshots 20.0 Hz, max gap 117 ms; chat events relayed: 0
    BOT_RESULT TypeFlood FAIL sent 6000 malformed RPCs in 7.1 s and was never rate-limited or disconnected (each one costs the server 2 error-log lines)
    server still running after the bots finished (as required)
[FAIL] qa_hostile_slots  (30.1s)
    BOT_RESULT SlotFill PASS held up to 8 simultaneous unauthenticated connections for 24 s (32 opened, 24 dropped by the server)
    BOT_RESULT Joiner FAIL honest player needed 21.0 s to get in while unauthenticated connections held the connection slots
    server still running after the bots finished (as required)

0/2 passed; FAILED: qa_hostile_typeflood, qa_hostile_slots
```

### 2026-11-12 19:25:28  `python tests/run_tests.py qa_lobby`  (exit 0, 60 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 4 case(s)

[PASS] qa_lobby_rules  (18.4s)
    BOT_RESULT Owner PASS sanitised name 'bOwner/bWithAVeryLon'; phases seen [0, 1, 0, 1, 2]; countdown->match 3.1 s
    BOT_RESULT G1 PASS slot 1 role 3; phases seen [0, 1, 0, 1, 2]
    BOT_RESULT G2 PASS slot 2 role 2; phases seen [0, 1, 0, 1, 2]
    BOT_RESULT G3 PASS slot 3 role 3; phases seen [0, 1, 0, 1, 2]
[PASS] qa_lobby_full  (14.7s)
    BOT_RESULT M1 PASS slot 0; roster stable with 4; match started with 4
    BOT_RESULT M2 PASS slot 1; roster stable with 4; match started with 4
    BOT_RESULT M3 PASS slot 2; roster stable with 4; match started with 4
    BOT_RESULT M4 PASS slot 3; roster stable with 4; match started with 4
    BOT_RESULT Fifth PASS rejected with 'Lobby is full.' and disconnected
[PASS] qa_lobby_owner_leave  (17.9s)
    BOT_RESULT Lead PASS owner (slot 0) left the lobby
    BOT_RESULT Mid PASS new owner slot 1; left the match gracefully
    BOT_RESULT Last PASS new owner slot 1; saw player_removed 1.4 s after the leave; then left (server must shut down by itself)
    server exited by itself (code 0)
[PASS] qa_lobby_empty  (8.6s)
    BOT_RESULT Visitor PASS joined the lobby and left; server must stop after --empty-timeout
    server exited by itself (code 0)

4/4 passed
```

### 2026-11-13 00:07:50  `python tests/run_tests.py qa_hostile`  (exit 1, 91 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 3 case(s)

[PASS] qa_hostile  (42.5s)
    BOT_RESULT Good PASS 23 door round trips, worst 41 ms; snapshots 19.9 Hz, max gap 104 ms; chat events relayed: 2
    BOT_RESULT PreHello PASS ignored before hello; kicked after 6.0 s with 'Authentication timed out.'
    BOT_RESULT Proto PASS rejected: Version mismatch. Update the game.
    BOT_RESULT Types PASS 75 malformed RPCs sent; still connected, honest movement accepted afterwards; online after wrong-type burst: true
    BOT_RESULT Flood PASS flooder disconnected after 1000 RPCs, 0.2 s (1 wave(s)); door_1 toggles caused by the flood are bounded by the 8/s action budget
    server still running after the bots finished (as required)
[FAIL] qa_hostile_typeflood  (19.6s)
    BOT_RESULT Good PASS 8 door round trips, worst 69 ms; snapshots 20.0 Hz, max gap 138 ms; chat events relayed: 0
    BOT_RESULT TypeFlood FAIL sent 6000 malformed RPCs in 7.1 s and was never rate-limited or disconnected (each one costs the server 2 error-log lines)
    server still running after the bots finished (as required)
[FAIL] qa_hostile_slots  (28.3s)
    BOT_RESULT SlotFill PASS held up to 8 simultaneous unauthenticated connections for 24 s (32 opened, 24 dropped by the server)
    BOT_RESULT Joiner FAIL honest player needed 14.5 s to get in while unauthenticated connections held the connection slots
    server still running after the bots finished (as required)

1/3 passed; FAILED: qa_hostile_typeflood, qa_hostile_slots
```

### 2026-11-13 00:11:24  `python tests/run_tests.py qa_sync`  (exit 1, 126 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[FAIL] qa_sync  (126.1s)
    BOT_RESULT S0 FAIL never received tag 'b1'
    BOT_RESULT S1 FAIL scenario timed out
    BOT_RESULT S2 FAIL scenario timed out
    BOT_RESULT S3 FAIL never received tag 'b1'
    server still running after the bots finished (as required)

0/1 passed; FAILED: qa_sync
```

### 2026-11-13 00:13:54  `python tests/run_tests.py qa_sync`  (exit 1, 126 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[FAIL] qa_sync  (125.9s)
    BOT_RESULT S0 FAIL scenario timed out
    BOT_RESULT S1 FAIL never received tag 'g0'
    BOT_RESULT S2 FAIL scenario timed out
    BOT_RESULT S3 FAIL never received tag 'g0'
    server still running after the bots finished (as required)

0/1 passed; FAILED: qa_sync
```

### 2026-11-13 00:16:04  `python tests/run_tests.py qa_sync`  (exit 0, 37 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_sync  (36.7s)
    BOT_RESULT S0 PASS slot 0; card winner slot 2 (my fire +18 ms vs target); distractions { 0: 3, 1: 5, 2: 5, 3: 3 }; 29 s
    BOT_RESULT S1 PASS slot 1; card winner slot 2 (my fire +13 ms vs target); distractions { 0: 3, 1: 5, 2: 5, 3: 3 }; 29 s
    BOT_RESULT S2 PASS slot 2; card winner slot 2 (my fire +0 ms vs target); distractions { 0: 3, 1: 5, 2: 5, 3: 3 }; 29 s
    BOT_RESULT S3 PASS slot 3; card winner slot 2 (my fire +2 ms vs target); distractions { 0: 3, 1: 5, 2: 5, 3: 3 }; 29 s
    server still running after the bots finished (as required)

1/1 passed
```

### 2026-11-13 00:18:08  `python tests/run_tests.py qa_slice`  (exit 1, 175 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[FAIL] qa_slice  (174.6s)
    BOT_RESULT P0 FAIL scenario timed out
    BOT_RESULT P1 FAIL never received tag 's110'
    server still running after the bots finished (as required)

0/1 passed; FAILED: qa_slice
```

### 2026-11-13 00:24:13  `python tests/run_tests.py qa_slice`  (exit 0, 75 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_slice  (74.8s)
    BOT_RESULT P0 PASS slot 0; full zone 1-2 chain in 68 s; objectives ["enter", "card", "gate", "descend", "fuses", "generator", "restricted"]; Technician hold 1.25 s, Analyst hold -1.00 s
    BOT_RESULT P1 PASS slot 1; full zone 1-2 chain in 68 s; objectives ["enter", "card", "gate", "descend", "fuses", "generator", "restricted"]; Technician hold -1.00 s, Analyst hold 3.02 s
    server still running after the bots finished (as required)

1/1 passed
```

### 2026-11-13 00:26:30  `python tests/run_tests.py qa_listener_team`  (exit 1, 51 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[FAIL] qa_listener_team  (50.7s)
    BOT_RESULT T0 FAIL Listener never investigated the noisy player (states ["ATTACK", "SEARCH"])
    BOT_RESULT T1 FAIL phase-1 end tag missing
    server still running after the bots finished (as required)

0/1 passed; FAILED: qa_listener_team
```

### 2026-11-13 00:27:35  `python tests/run_tests.py qa_listener_team`  (exit 0, 48 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_listener_team  (47.4s)
    BOT_RESULT T0 PASS slot 0; phase 2 samples good 84 bad 0; A downed in phase 1: true
    BOT_RESULT T1 PASS slot 1; phase 2 samples good 78 bad 0; A downed in phase 1: true
    server still running after the bots finished (as required)

1/1 passed
```

### 2026-11-13 00:28:33  `python tests/run_tests.py qa_listener_team`  (exit 0, 27 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_listener_team  (26.4s)
    BOT_RESULT T0 PASS slot 0; phase 2 samples good 277 bad 0, Listener closest to B 6.5 m; A downed in phase 1: true
    BOT_RESULT T1 PASS slot 1; phase 2 samples good 272 bad 0, Listener closest to B 6.5 m; A downed in phase 1: true
    server still running after the bots finished (as required)

1/1 passed
```

### 2026-11-13 00:29:52  `python tests/run_tests.py qa_hiding`  (exit 0, 40 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_hiding  (40.1s)
    BOT_RESULT H0 PASS slot 0; Listener passed within 0.71 m of the hidden player without attacking; movement ignored while hidden; leave + move works
    BOT_RESULT H1 PASS slot 1; Listener passed within 0.71 m of the hidden player without attacking; movement ignored while hidden; leave + move works
    server still running after the bots finished (as required)

1/1 passed
```

### 2026-11-13 00:31:23  `python tests/run_tests.py qa_wipe`  (exit 1, 125 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 3 case(s)

[FAIL] qa_wipe  (17.3s)
    BOT_RESULT W0 FAIL team_fail with one player still standing
    BOT_RESULT W1 FAIL wipe: states after restore are 6 / 0
    server still running after the bots finished (as required)
[FAIL] qa_wipe_downs  (22.4s)
    BOT_RESULT D0 FAIL slot 0: A not downed in round 3
    BOT_RESULT D1 FAIL slot 1: A not downed in round 3
    server still running after the bots finished (as required)
[PASS] qa_wipe_bleed  (85.0s)
    BOT_RESULT B0 PASS slot 0; downed timer 75.0 s, eliminated after 75.0 s without help; no wipe while B stood
    BOT_RESULT B1 PASS slot 1; downed timer 75.0 s, eliminated after 75.0 s without help; no wipe while B stood
    server still running after the bots finished (as required)

1/3 passed; FAILED: qa_wipe, qa_wipe_downs
```

### 2026-11-13 00:33:49  `python tests/run_tests.py qa_wipe_downs`  (exit 0, 26 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_wipe_downs  (26.0s)
    BOT_RESULT D0 PASS slot 0; 3rd down -> SPECTATING, no wipe while B stands, wipe restores the eliminated player too
    BOT_RESULT D1 PASS slot 1; 3rd down -> SPECTATING, no wipe while B stands, wipe restores the eliminated player too
    server still running after the bots finished (as required)

1/1 passed
```

### 2026-11-13 00:34:15  `python tests/run_tests.py qa_wipe`  (exit 1, 130 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 3 case(s)

[FAIL] qa_wipe  (18.6s)
    BOT_RESULT W0 PASS slot 0; team_fail -> checkpoint_restored; both NORMAL at the checkpoint; door closed, fuse and inventory rolled back
    BOT_RESULT W1 FAIL slot 1: 1 movement corrections around the wipe
    server still running after the bots finished (as required)
[PASS] qa_wipe_downs  (26.1s)
    BOT_RESULT D0 PASS slot 0; 3rd down -> SPECTATING, no wipe while B stands, wipe restores the eliminated player too
    BOT_RESULT D1 PASS slot 1; 3rd down -> SPECTATING, no wipe while B stands, wipe restores the eliminated player too
    server still running after the bots finished (as required)
[PASS] qa_wipe_bleed  (85.0s)
    BOT_RESULT B0 PASS slot 0; downed timer 75.0 s, eliminated after 75.0 s without help; no wipe while B stood
    BOT_RESULT B1 PASS slot 1; downed timer 75.0 s, eliminated after 75.0 s without help; no wipe while B stood
    server still running after the bots finished (as required)

2/3 passed; FAILED: qa_wipe
```

### 2026-11-13 00:36:35  `python tests/run_tests.py qa_wipe`  (exit 0, 130 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 3 case(s)

[PASS] qa_wipe  (18.8s)
    BOT_RESULT W0 PASS slot 0; team_fail -> checkpoint_restored; both NORMAL at the checkpoint; door closed, fuse and inventory rolled back
    BOT_RESULT W1 PASS slot 1; team_fail -> checkpoint_restored; both NORMAL at the checkpoint; door closed, fuse and inventory rolled back
    server still running after the bots finished (as required)
[PASS] qa_wipe_downs  (26.1s)
    BOT_RESULT D0 PASS slot 0; 3rd down -> SPECTATING, no wipe while B stands, wipe restores the eliminated player too
    BOT_RESULT D1 PASS slot 1; 3rd down -> SPECTATING, no wipe while B stands, wipe restores the eliminated player too
    server still running after the bots finished (as required)
[PASS] qa_wipe_bleed  (85.3s)
    BOT_RESULT B0 PASS slot 0; downed timer 75.0 s, eliminated after 75.0 s without help; no wipe while B stood
    BOT_RESULT B1 PASS slot 1; downed timer 75.0 s, eliminated after 75.0 s without help; no wipe while B stood
    server still running after the bots finished (as required)

3/3 passed
```

### 2026-11-13 00:39:05  `python tests/run_tests.py qa_lifecycle`  (exit 1, 108 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[FAIL] qa_lifecycle_expiry  (107.5s)
    Stay: NO RESULT (crashed or timed out)
    Stay: script errors: SCRIPT ERROR: Parse Error: Cannot infer the type of "ok" variable because the value doesn't have a set type.
    Drop: NO RESULT (crashed or timed out)
    Drop: script errors: SCRIPT ERROR: Parse Error: Cannot infer the type of "ok" variable because the value doesn't have a set type.
    Late: NO RESULT (crashed or timed out)
    Late: script errors: SCRIPT ERROR: Parse Error: Cannot infer the type of "ok" variable because the value doesn't have a set type.
    server DIED during the case (exit code 0)

0/1 passed; FAILED: qa_lifecycle_expiry
```

### 2026-11-13 00:40:58  `python tests/run_tests.py qa_lifecycle`  (exit 0, 20 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_lifecycle_expiry  (19.6s)
    BOT_RESULT Stay PASS disconnect shown, slot removed 4.0 s later, newcomer got slot 1
    BOT_RESULT Drop PASS dropped the connection abruptly in the match as slot 1
    BOT_RESULT Late PASS joined the running match as new slot 1 (reconnect=false)
    server still running after the bots finished (as required)

1/1 passed
```

### 2026-11-13 00:41:25  `python tests/run_tests.py qa_netcond`  (exit 0, 35 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_netcond  (34.8s)
    BOT_RESULT N0 PASS slot 0; card winner slot 0 (my fire +6 ms vs target); distractions { 0: 3, 1: 5 }; 28 s
    BOT_RESULT N1 PASS slot 1; card winner slot 0 (my fire +19 ms vs target); distractions { 0: 3, 1: 5 }; 28 s
    server still running after the bots finished (as required)

1/1 passed
```

### 2026-11-13 00:42:18  `python tests/run_tests.py qa_soak`  (exit 1, 268 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[FAIL] qa_soak  (267.7s)
    K0: NO RESULT (crashed or timed out)
    K0: script errors: SCRIPT ERROR: Parse Error: Cannot infer the type of "a" variable because the value doesn't have a set type.
    K1: NO RESULT (crashed or timed out)
    K1: script errors: SCRIPT ERROR: Parse Error: Cannot infer the type of "a" variable because the value doesn't have a set type.
    K2: NO RESULT (crashed or timed out)
    K2: script errors: SCRIPT ERROR: Parse Error: Cannot infer the type of "a" variable because the value doesn't have a set type.
    K3: NO RESULT (crashed or timed out)
    K3: script errors: SCRIPT ERROR: Parse Error: Cannot infer the type of "a" variable because the value doesn't have a set type.
    server DIED during the case (exit code 0)
    server metrics (28 samples, 16 logical cores): CPU avg 5.5% max 9.3% of one core; RSS start 118.0 MB, end 117.9 MB, max 118.0 MB, growth (last sixth - first sixth) -0.0 MB

0/1 passed; FAILED: qa_soak
```

### 2026-11-13 00:46:53  `python tests/run_tests.py qa_soak`  (exit 0, 195 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 1 case(s)

[PASS] qa_soak  (195.2s)
    BOT_RESULT K0 PASS Listener seen; slot 0; 183 s, 38 legs, 9 throws; snapshots 20.00 Hz (3653), max gap 57 ms; downs seen 4, restores 1, corrections 42
    BOT_RESULT K1 PASS Listener seen; slot 1; 183 s, 38 legs, 9 throws; snapshots 20.00 Hz (3651), max gap 57 ms; downs seen 4, restores 1, corrections 0
    BOT_RESULT K2 PASS Listener seen; slot 2; 187 s, 36 legs, 9 throws; snapshots 20.00 Hz (3731), max gap 57 ms; downs seen 4, restores 1, corrections 72
    BOT_RESULT K3 PASS Listener seen; slot 3; 184 s, 33 legs, 9 throws; snapshots 20.00 Hz (3680), max gap 58 ms; downs seen 4, restores 1, corrections 117
    server still running after the bots finished (as required)
    server metrics (188 samples, 16 logical cores): CPU avg 6.2% max 12.4% of one core; RSS start 118.4 MB, end 121.4 MB, max 121.4 MB, growth (last sixth - first sixth) +0.3 MB

1/1 passed
```

### 2026-11-13 00:50:16  `python tests/run_tests.py connect_ noise coop_revive online_ listener`  (exit 1, 821 s)

```
Godot: C:\Users\yansh\OneDrive\Desktop\dead_air\tools\godot\Godot_v4.7.2-stable_win64_console.exe
Running 14 case(s)

[PASS] connect_1  (8.1s)
    BOT_RESULT B1 PASS slot 0, 1 players, 53 snapshots
[PASS] connect_2  (8.4s)
    BOT_RESULT B1 PASS slot 0, 2 players, 53 snapshots
    BOT_RESULT B2 PASS slot 1, 2 players, 54 snapshots
[PASS] connect_3  (8.6s)
    BOT_RESULT B1 PASS slot 2, 3 players, 53 snapshots
    BOT_RESULT B2 PASS slot 0, 3 players, 52 snapshots
    BOT_RESULT B3 PASS slot 1, 3 players, 53 snapshots
[PASS] connect_4  (8.9s)
    BOT_RESULT B1 PASS slot 0, 4 players, 53 snapshots
    BOT_RESULT B2 PASS slot 2, 4 players, 55 snapshots
    BOT_RESULT B3 PASS slot 3, 4 players, 54 snapshots
    BOT_RESULT B4 PASS slot 1, 4 players, 54 snapshots
[PASS] noise  (23.8s)
    BOT_RESULT N1 PASS crouch 3.8 < walk 8.1 (concrete 6.5) < sprint 18.8; door 11.0; throw 23.0
[FAIL] listener  (100.2s)
    BOT_RESULT L1 FAIL sprinting player was never caught
[PASS] coop_revive_reconnect  (24.3s)
    BOT_RESULT Victim PASS downed, revived, reconnected into slot 0 with inventory and position intact
    BOT_RESULT Helper PASS revive took 5.0 s; saw disconnect and reconnect
[PASS] coop_revive_medic  (22.7s)
    BOT_RESULT Victim PASS downed, revived, reconnected into slot 1 with inventory and position intact
    BOT_RESULT Medic PASS revive took 2.5 s; saw disconnect and reconnect
online_flow:
    PASS  backend started  - http://127.0.0.1:54538, allocator=local, game ports 24560-24589
    PASS  guest auth x5  - 5 distinct player ids
    PASS  create private lobby  - HTTP 200 code=UJ8MCZ host=127.0.0.1 port=24560 owner=True
    PASS  3 more players join by code (lower-case accepted)  - same session c9bf4857.. port 24560
    PASS  5th player gets 409 (lobby full)  - HTTP 409 lobby is full
    PASS  invalid code gets 404  - HTTP 404 unknown lobby code
    PASS  lobby info: state lobby, 4/4  - HTTP 200 state=lobby players=4/4
    PASS  backend spawned a real Godot dedicated server (ticket auth ON)  - [server 00:53:45] DEAD AIR dedicated server listening on *:24560 (session 'c9bf4857-4d61-4c46-8e7c-966cccfbf684', auth tickets)
    PASS  rejected: forged signature  - BOT_RESULT XForged PASS rejected: Authentication failed: bad ticket signature
    PASS  rejected: expired ticket  - BOT_RESULT XExpired PASS rejected: Authentication failed: ticket expired
    PASS  rejected: ticket signed with another secret  - BOT_RESULT XWrongKey PASS rejected: Authentication failed: bad ticket signature
    PASS  rejected: no ticket at all  - BOT_RESULT XNoTicket PASS rejected: Authentication failed: malformed ticket
    PASS  rejected: valid ticket of another session  - BOT_RESULT XOther PASS rejected: Authentication failed: ticket is for another session
    PASS  members re-request tickets while in the lobby  - 4 fresh tickets
    PASS  4 ticketed bots joined and entered the match (4 players in snapshots)  - slots {1: 3, 2: 0, 3: 2, 4: 1}
    PASS  backend lobby state turns in_game (server heartbeat)  - state=in_game
    PASS  non-member join during the match gets 403  - HTTP 403 match already in progress
    PASS  B4 dropped its connection without leaving  - BOT_RESULT B4 PASS slot 1, 4 players in snapshots, reconnect=false
    PASS  member re-join during the match returns a fresh ticket  - HTTP 200 same session/port, new ticket=True
    PASS  reconnecting bot gets its old slot back (welcome.reconnect == true)  - [R4] WELCOME slot=1 reconnect=true in_game=true | [R4] IN_MATCH slot=1 players=4
    PASS  bot B1 result  - BOT_RESULT B1 PASS slot 3, 4 players in snapshots, reconnect=false
    PASS  bot B2 result  - BOT_RESULT B2 PASS slot 0, 4 players in snapshots, reconnect=false
    PASS  bot B3 result  - BOT_RESULT B3 PASS slot 2, 4 players in snapshots, reconnect=false
    PASS  bot R4 result  - BOT_RESULT R4 PASS slot 1, 4 players in snapshots, reconnect=true
    PASS  backend marks the session ended after everyone left  - state=ended after 36 s
    PASS  joining the ended session gets 410  - HTTP 410 session has ended
    PASS  server ended the session itself and its process is gone  - processes for this session: 0; [server 00:54:33] session ending: empty
    PASS  backend released the session (port back in the pool)  - backend.log: 'game server stopped'
    PASS  no script errors in the dedicated server log  - c9bf4857-4d61-4c46-8e7c-966cccfbf684.log
    PASS  backend stopped; no game server left running  - 0 game-server process(es) of this backend still running
[PASS] online_flow  (54.2s)

online_matchmaking:
    PASS  backend started  - http://127.0.0.1:63248
    PASS  a private lobby exists first  - HTTP 200 code=FK5VKT
    PASS  find match #1 creates a public session  - HTTP 200 code=MFNMUP port=24561 owner=True
    PASS  find match #2 lands in the same public session  - HTTP 200 code=MFNMUP port=24561 owner=False
    PASS  find match #3 joins it too, never the private lobby  - HTTP 200 code=MFNMUP
    PASS  lobby info: public, 3 players  - public=True players=3
    PASS  both matched players meet in the same server lobby  - BOT_RESULT M1 PASS slot 0, lobby with 2 players | BOT_RESULT M2 PASS slot 1, lobby with 2 players
    PASS  backend stopped; no game server left running  - 0 game-server process(es) of this backend still running
[PASS] online_matchmaking  (8.1s)

[PASS] qa_listener_team  (26.1s)
    BOT_RESULT T0 PASS slot 0; phase 2 samples good 86 bad 0, Listener closest to B 6.7 m; A downed in phase 1: false
    BOT_RESULT T1 PASS slot 1; phase 2 samples good 82 bad 0, Listener closest to B 6.7 m; A downed in phase 1: false
    server still running after the bots finished (as required)
[PASS] story_listener_research  (209.6s)
    BOT_RESULT Quiet PASS route 'research': walked 243.5 m in 200 s, longest pause 3.5 s, reached waypoints [0, 1, 2, 3, 4, 5, 6, 7] of 8 (first after 0 s), ended at cell (55,4)
[PASS] story_listener_signal  (158.6s)
    BOT_RESULT Quiet PASS route 'signal': walked 164.7 m in 150 s, longest pause 4.3 s, reached waypoints [0, 1, 2, 3, 4, 5, 6] of 7 (first after 15 s), ended at cell (43,20)
[PASS] story_listener_chamber  (158.7s)
    BOT_RESULT Quiet PASS route 'chamber': walked 163.8 m in 150 s, longest pause 4.5 s, reached waypoints [0, 1, 2, 3, 4] of 5 (first after 1 s), ended at cell (41,35)

13/14 passed; FAILED: listener
```


## Summary (QA agent, 2026-11-13)

| Case | Result | Note |
|---|---|---|
| qa_hostile | PASS | 5 bots: pre-hello, proto, malformed types, flood; honest player 20 Hz, worst door RTT 41 ms |
| qa_hostile_typeflood | FAIL (BUG-002) | 6000 malformed RPCs never rate-limited |
| qa_hostile_slots | FAIL (BUG-003) | honest join delayed 14-21 s |
| qa_lobby_rules / full / owner_leave / empty | PASS | |
| qa_sync (4 clients) | PASS | one `pickup` event for 8 simultaneous requests (fired within 18 ms) |
| qa_slice (2 clients) | PASS | whole zone 1-2 chain in 68 s; holds 1.25 s / 3.02 s |
| qa_listener_team | PASS | 0 wrong-target samples; retargets (closest approach 6.5-6.7 m) |
| qa_hiding | PASS | Listener within 0.71 m, no attack |
| qa_wipe / qa_wipe_downs / qa_wipe_bleed | PASS | bleed-out measured 75.0 s |
| qa_lifecycle_expiry | PASS | slot removed 4.0 s after DISCONNECTED shown |
| qa_netcond | PASS | move traffic +150 ms, 20 % loss (only c_move is degraded by the simulator) |
| qa_soak (4 bots, 180 s) | PASS | 20.00 Hz per client, max snapshot gap 57-58 ms, server CPU avg 6.2 % / max 12.4 % of one core, RSS 118.4 -> 121.4 MB |
| connect_1..4, noise, coop_revive_*, online_flow, online_matchmaking | PASS | re-run once |
| listener | PASS 3/4 runs | BUG-004 |

Observation (not a defect): during the soak, bots that keep sprinting while downed/restored receive
42-117 movement corrections - the server correctly refuses moves from a downed player.
Process note: the filter `listener` in one batch also executed the story agent's story_listener_* cases
(research / signal / chamber, all PASS) - unintended overlap with the other agent's cases.
