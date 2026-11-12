class_name BotScenario
extends Node
## Base class for scripted bot scenarios. Override run(); call check() for
## assertions (a failed check ends the bot with FAIL and the given message).

var bot: Node
var detail := "ok"


func run() -> void:
	pass


func check(cond: bool, message: String) -> bool:
	if not cond:
		bot.call(&"fail", message)
		# Park forever: finish() quits the process.
		await get_tree().create_timer(9999.0).timeout
	return cond
