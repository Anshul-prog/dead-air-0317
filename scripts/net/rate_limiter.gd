class_name RateLimiter
extends RefCounted
## Per-peer token buckets keyed by message class. Messages over budget are dropped;
## sustained abuse accumulates strikes so the session can disconnect the peer.

const BUDGETS := {
	# key: [tokens per second, burst]
	&"move": [45.0, 60.0],
	&"action": [8.0, 12.0],
	&"lobby": [5.0, 10.0],
	&"chat": [1.0, 4.0],
	&"hello": [0.5, 3.0],
}

var _tokens: Dictionary = {}
var _last: Dictionary = {}
var strikes := 0


func allow(key: StringName) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	var b: Array = BUDGETS.get(key, [5.0, 10.0])
	var tokens: float = _tokens.get(key, b[1])
	tokens = minf(b[1], tokens + (now - float(_last.get(key, now))) * float(b[0]))
	_last[key] = now
	if tokens < 1.0:
		_tokens[key] = tokens
		strikes += 1
		return false
	_tokens[key] = tokens - 1.0
	return true
