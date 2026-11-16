extends "res://scripts/test/scenarios/qa_lib.gd"
## A client cannot cause a scare. Server: plain (new game, Surface Yard: no scare is
## authored there), --listener-off --test-hooks.
## The bot tries every client path it has: an interact on scare ids, chat commands, and a
## direct call of the server->client event RPC (refused by the engine: authority only).
## tests/cases_scares.py additionally asserts that scripts/autoload/net.gd has no
## client->server scare RPC.


func run() -> void:
	await join(1)
	await bot.wait(1.0)
	for id: StringName in [&"z1_glimpse", &"z2_silhouette", &"scare", &"z3_glass"]:
		bot.interact(id)
	say("/scare z1_glimpse")
	await bot.wait(1.2)
	say("/scare_all")
	# Forged server->client RPC sent to the server: the engine drops it (authority only).
	Net.s_event.rpc_id(1, &"scare", {"id": "z1_glimpse", "kind": "glimpse", "pos": Vector3.ZERO, "params": {}})
	await bot.wait(15.0)
	await check(bot.count_events(&"scare") == 0, "a scare arrived after forged requests: %s" % str(bot.last_event(&"scare")))
	await check(bot.in_match and Net.is_online(), "the bot was disconnected")
	detail = "forged interact / chat / RPC attempts: 0 scares in 15 s"
