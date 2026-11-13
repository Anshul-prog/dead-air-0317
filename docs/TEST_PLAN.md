# DEAD AIR: 03:17 - TEST PLAN (independent QA)

All automated cases use a real headless dedicated server and real headless bot clients on loopback:
`python tests/run_tests.py <case>` (or `python tests/qa_record.py <case>` to also append the output to
TEST_RESULTS.md). Scenarios: `scripts/test/scenarios/qa_*.gd`; case table: `tests/cases_qa.py`.
Defects: BUG_TRACKER.md.

| # | Feature | Case(s) | Status |
|---|---|---|---|
| 1 | Connect 1-4 clients, snapshots, player list | connect_1..4 | PASS automated |
| 2 | Lobby: first player owner, name sanitising, role/ready, start rules, countdown cancel | qa_lobby_rules | PASS automated |
| 3 | Full lobby rejects the 5th player | qa_lobby_full | PASS automated |
| 4 | Owner leaves lobby -> ownership moves to lowest slot; graceful leave in match; last leave ends session | qa_lobby_owner_leave | PASS automated |
| 5 | Empty lobby timeout shuts the server down | qa_lobby_empty | PASS automated |
| 6 | Reconnect window expiry frees the slot; same identity later joins as a new player | qa_lifecycle_expiry | PASS automated |
| 7 | Reconnect inside the window keeps slot / inventory / position | coop_revive_reconnect | PASS automated |
| 8 | Door replication to all clients | qa_sync, qa_slice | PASS automated |
| 9 | Pickup replication; two+ clients grabbing one pickup in the same instant -> exactly one succeeds | qa_sync | PASS automated |
| 10 | Key item shared in GameState for all; key door locked without it, open for all after | qa_sync | PASS automated |
| 11 | Distraction pickup raises only the picker's count; second claim on a taken pickup ignored | qa_sync | PASS automated |
| 12 | Zones 1-2 slice: card, gate, lift, fuses, panel holds (Technician 1.2 s / other 3.0 s), cancel by walking away, generator, flags, objectives, autosave events, powered door | qa_slice | PASS automated |
| 13 | Noise system: footsteps, surfaces, occlusion, throw | noise | PASS automated |
| 14 | Listener: silence ignored, distraction investigated, search, return, hunt, attack | listener | PASS automated (3 of 4 runs; 1 flake = BUG-004) |
| 15 | Listener picks the noisy player's position, not the silent one; retargets after roles swap | qa_listener_team | PASS automated |
| 16 | Hiding: silent hidden player not attacked with the Listener 0.7 m away; movement/actions ignored while hidden; leaving works | qa_hiding | PASS automated |
| 17 | Down / revive (Medic 2.5 s vs 5 s, range, med kit, noise) | coop_revive_reconnect, coop_revive_medic | PASS automated |
| 18 | Team wipe -> team_fail -> checkpoint_restored; all NORMAL at the checkpoint; door/fuse/inventory rolled back | qa_wipe | PASS automated |
| 19 | Third down = eliminated (no wipe while a team-mate stands, cannot be revived), restored by the next wipe | qa_wipe_downs | PASS automated |
| 20 | Bleed-out (75 s) eliminates an unaided downed player | qa_wipe_bleed | PASS automated |
| 21 | Hostile / malformed input: pre-hello RPCs, wrong protocol, NaN/INF/huge/wrong-type payloads, forged s_* RPCs, double hello, RPC flood kick | qa_hostile | PASS automated |
| 22 | Flood of undecodable RPCs is rate-limited / kicked | qa_hostile_typeflood | FAIL BUG-002 |
| 23 | Honest player can join while unauthenticated sockets are held open | qa_hostile_slots | FAIL BUG-003 |
| 24 | Network conditions: client move traffic 150 ms late and 20 % lost, 2 clients, replication + race | qa_netcond | PASS automated (only c_move is degraded by the bot simulator) |
| 25 | Soak: 4 clients, active Listener, 3 min: snapshot rate, max gap, server CPU / RSS | qa_soak | PASS automated |
| 26 | Backend lobby / matchmaking flow | online_flow, online_matchmaking | PASS automated |
| 27 | Zone 3-5 story chain (research, signal, final choice) | story_* (another agent) | PASS (2026-11-13 full run): story_broadcast, story_silence, story_wrong_code, story_sync_timeout, story_listener_research/signal/chamber; both endings covered by the playthroughs |
| 28 | Server-to-client packet loss / latency, jitter, bandwidth | - | NOT TESTED: the bot simulator (Net.sim_latency / sim_loss) only affects client->server c_move; no tool to shape the other direction |
| 29 | Shorter bleed-out / revive timings, 3rd-down with timers | - | NOT TESTED (shortened): timings are not configurable from the command line; bleed-out is tested at its real 75 s |
| 30 | Real-hardware client rendering, audio, UI, input devices, controller | - | NOT TESTED: headless suite has no display / audio; screenshot tooling exists but visual QA is manual |
| 31 | Auth tickets (HMAC) with the backend in production mode | online_flow covers the issued-ticket join | PASS automated (basic); ticket forgery / expiry not tested here |
