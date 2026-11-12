class_name BackendClient
extends Node
## Thin async wrapper around the lobby / matchmaking REST API (docs/BACKEND.md).
## Every call returns {"ok": bool, "data": Dictionary, "error": String, "code": int}.
## This is the only place that knows the backend exists; identity providers
## (guest today, Steam / EOS later) plug in behind authenticate().

static var _token := ""
static var _player_id := ""


func base_url() -> String:
	return Settings.backend_url()


func _request(method: int, path: String, body: Variant = null, auth: bool = true) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 12.0
	add_child(http)
	var headers: PackedStringArray = ["Content-Type: application/json"]
	if auth and _token != "":
		headers.append("Authorization: Bearer " + _token)
	var err := http.request(base_url() + path, headers, method, JSON.stringify(body) if body != null else "")
	if err != OK:
		http.queue_free()
		return {"ok": false, "data": {}, "error": "Cannot reach the lobby service.", "code": 0}
	var res: Array = await http.request_completed
	http.queue_free()
	var code: int = res[1]
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "data": {}, "error": "Cannot reach the lobby service at %s." % base_url(), "code": 0}
	var parsed: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	var data: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	if code >= 200 and code < 300:
		return {"ok": true, "data": data, "error": "", "code": code}
	return {"ok": false, "data": data, "error": _message(code, data), "code": code}


func _message(code: int, data: Dictionary) -> String:
	match code:
		401:
			return "Sign-in expired. Try again."
		403:
			return "That match is already in progress."
		404:
			return "No lobby with that code."
		409:
			return "That lobby is full."
		410:
			return "That session has ended."
		429:
			return "Too many requests. Wait a moment."
		503:
			return "No game server is available right now."
	var detail: Variant = data.get("detail", "")
	return "Lobby service error %d. %s" % [code, detail if detail is String else ""]


## Guest identity. Re-used for the lifetime of the process so reconnects keep the same player id.
func authenticate() -> Dictionary:
	if _token != "":
		return {"ok": true, "data": {"player_id": _player_id}, "error": "", "code": 200}
	var res := await _request(HTTPClient.METHOD_POST, "/v1/auth/guest",
		{"display_name": String(Settings.get_value("player_name")).left(20)}, false)
	if res.ok:
		_token = String(res.data.get("token", ""))
		_player_id = String(res.data.get("player_id", ""))
	return res


func _authed(method: int, path: String, body: Variant = null) -> Dictionary:
	var a := await authenticate()
	if not a.ok:
		return a
	var res := await _request(method, path, body)
	if res.code == 401:
		_token = ""
		a = await authenticate()
		if not a.ok:
			return a
		res = await _request(method, path, body)
	return res


func create_lobby(public: bool) -> Dictionary:
	return await _authed(HTTPClient.METHOD_POST, "/v1/lobbies", {"public": public, "region": "local"})


func join_lobby(code: String) -> Dictionary:
	return await _authed(HTTPClient.METHOD_POST, "/v1/lobbies/%s/join" % code.strip_edges().to_upper().uri_encode())


func find_match() -> Dictionary:
	return await _authed(HTTPClient.METHOD_POST, "/v1/matchmaking/find", {"region": "local"})


func leave_lobby(code: String) -> Dictionary:
	return await _authed(HTTPClient.METHOD_POST, "/v1/lobbies/%s/leave" % code.uri_encode())
