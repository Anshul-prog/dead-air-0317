extends "res://scripts/test/scenarios/qa_lib.gd"
## Soak: 4 clients move (walk / sprint / crouch), throw distractions and get hunted by the active Listener
## for --duration seconds (default 180). Server: --start=fuses (Listener active), sampled by the runner.
## Asserts: nobody lost the connection, snapshot rate stays near 20 Hz, no long stall, the server keeps answering.


func run() -> void:
	var secs := float(arg("duration", "180"))
	await join(4)
	var me: int = bot.slot
	await bot.wait(1.0)
	if me == 0:
		say("/listener_here")
	bot.reset_snap_stats()
	var t0 := now_ms()
	var legs := 0
	var throws := 0
	var next_throw := t0 + 8000 + me * 2500
	var corr0 := corrections()
	var a: Vector3 = bot.cell(14 + me, 9)
	var b: Vector3 = bot.cell(22 + me, 9)
	var worst_gap_t := 0
	var listener_seen := false
	while now_ms() - t0 < int(secs * 1000.0) and Net.is_online():
		var mode := legs % 3
		var spd := [4.0, 5.8, 2.0][mode] as float
		await bot.walk_to(b if legs % 2 == 0 else a, spd, mode == 2)
		legs += 1
		if now_ms() >= next_throw:
			Net.c_throw.rpc_id(1, Vector3(1, 0.12, 0).normalized())
			throws += 1
			next_throw = now_ms() + 15000
		listener_seen = listener_seen or l_state() >= 0
		if bot.snap_gap_max_msec > worst_gap_t:
			worst_gap_t = bot.snap_gap_max_msec
	var hz := snap_hz()
	var elapsed := (now_ms() - t0) / 1000.0
	await check(Net.is_online(), "slot %d lost its connection during the soak" % me)
	await check(hz > 17.0, "slot %d: snapshot rate %.1f Hz" % [me, hz])
	await check(bot.snap_gap_max_msec < 1000, "slot %d: snapshot gap of %d ms" % [me, bot.snap_gap_max_msec])
	detail = ("Listener seen; " if listener_seen else "Listener NEVER seen; ") + "slot %d; %.0f s, %d legs, %d throws; snapshots %.2f Hz (%d), max gap %d ms; downs seen %d, restores %d, corrections %d" % [
		me, elapsed, legs, throws, hz, bot.snapshots, bot.snap_gap_max_msec, bot.count_events(&"downed"), bot.count_events(&"checkpoint_restored"), corrections() - corr0]
