class_name BackendClient
extends Node
## Thin async wrapper around the lobby / matchmaking REST API (docs/BACKEND.md).
## Every call returns {"ok": bool, "data": Dictionary, "error": String, "code": int}
## where "error" is a message that can be shown to the player as it is and
## "code" is the HTTP status (0 = the service could not be reached).
## This is the only place that knows the backend exists; identity providers
## (guest today, Steam / EOS later) plug in behind authenticate().

const CODE_ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 6
const NAME_MAX := 20

static var _token := ""
static var _player_id := ""
static var _auth_name := ""
static var _auth_url := ""


func base_url() -> String:
	return Settings.backend_url().strip_edges().trim_suffix("/")


## Keeps only characters that can appear in an invitation code (upper-cased).
static func clean_code(raw: String) -> String:
	var out := ""
	for ch in raw.to_upper():
		if CODE_ALPHABET.contains(ch):
			out += ch
	return out.left(CODE_LENGTH)


## Same rule as the backend: letters, digits, space, _ - . ; 1-20 characters.
static func clean_name(raw: String) -> String:
	var out := ""
	for i in raw.length():
		var c := raw.unicode_at(i)
		var ch := raw[i]
		var letter := ch.to_upper() != ch.to_lower()
		if letter or (c >= 48 and c <= 57) or ch == " " or ch == "_" or ch == "-" or ch == ".":
			out += ch
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.left(NAME_MAX)


static func player_id() -> String:
	return _player_id


static func has_identity() -> bool:
	return _token != ""


func _fail(message: String, code: int = 0, data: Dictionary = {}) -> Dictionary:
	return {"ok": false, "data": data, "error": message, "code": code}


func _request(method: int, path: String, body: Variant = null, auth: bool = true) -> Dictionary:
	var url := base_url()
	if not (url.begins_with("http://") or url.begins_with("https://")):
		return _fail("The lobby service address must start with http:// or https://.")
	var http := HTTPRequest.new()
	http.timeout = 10.0
	add_child(http)
	var headers: PackedStringArray = ["Content-Type: application/json"]
	if auth and _token != "":
		headers.append("Authorization: Bearer " + _token)
	var err := http.request(url + path, headers, method, JSON.stringify(body) if body != null else "")
	if err != OK:
		http.queue_free()
		return _fail("Cannot reach the lobby service at %s. Check the address." % url)
	var res: Array = await http.request_completed
	http.queue_free()
	var code: int = res[1]
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		if res[0] == HTTPRequest.RESULT_TIMEOUT:
			return _fail("The lobby service at %s did not answer in time." % url)
		return _fail("Cannot reach the lobby service at %s. Is it running?" % url)
	var parsed: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	var data: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	if code >= 200 and code < 300:
		return {"ok": true, "data": data, "error": "", "code": code}
	var retry := ""
	for h: String in (res[2] as PackedStringArray):
		if h.to_lower().begins_with("retry-after:"):
			retry = h.get_slice(":", 1).strip_edges()
	return _fail(_message(code, data, retry), code, data)


func _message(code: int, data: Dictionary, retry_after: String = "") -> String:
	match code:
		401:
			return "Sign-in expired. Try again."
		403:
			return "That match is already in progress."
		404:
			return "No lobby with that code. Check the code and try again."
		409:
			return "That lobby is full (4 players)."
		410:
			return "That session has ended."
		422:
			return "The lobby service rejected the request. Check your player name (1-20 letters, digits or spaces)."
		429:
			if retry_after.is_valid_int() and int(retry_after) > 0:
				return "Too many requests. Try again in %d seconds." % int(retry_after)
			return "Too many requests. Wait a moment and try again."
		503:
			return "No game server is available right now. Try again shortly."
	if code >= 500:
		return "The lobby service had an internal error (%d). Try again." % code
	var detail: Variant = data.get("detail", "")
	return ("Lobby service error %d. %s" % [code, detail if detail is String else ""]).strip_edges()


## Guest identity. Re-used for the lifetime of the process so reconnects keep the
## same player id; a changed display name or service address signs in again.
func authenticate() -> Dictionary:
	var wanted := String(Settings.get_value("player_name")).left(NAME_MAX)
	if _token != "" and _auth_name == wanted and _auth_url == base_url():
		return {"ok": true, "data": {"player_id": _player_id}, "error": "", "code": 200}
	_token = ""
	var res := await _request(HTTPClient.METHOD_POST, "/v1/auth/guest", {"display_name": wanted}, false)
	if res.ok:
		_token = String(res.data.get("token", ""))
		_player_id = String(res.data.get("player_id", ""))
		_auth_name = wanted
		_auth_url = base_url()
		if _token == "":
			return _fail("The lobby service sent an unexpected sign-in answer.", res.code)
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


## Create / join / find answers must carry everything needed to connect.
func _join_result(res: Dictionary) -> Dictionary:
	if not res.ok:
		return res
	var d: Dictionary = res.data
	if String(d.get("host", "")) == "" or int(d.get("port", 0)) <= 0 or String(d.get("ticket", "")) == "":
		return _fail("The lobby service sent an incomplete answer.", res.code, d)
	return res


func health() -> Dictionary:
	return await _request(HTTPClient.METHOD_GET, "/health", null, false)


func create_lobby(public: bool) -> Dictionary:
	return _join_result(await _authed(HTTPClient.METHOD_POST, "/v1/lobbies", {"public": public, "region": "local"}))


func join_lobby(code: String) -> Dictionary:
	var c := clean_code(code)
	if c.length() != CODE_LENGTH:
		return _fail("Invitation codes have %d characters." % CODE_LENGTH, 404)
	return _join_result(await _authed(HTTPClient.METHOD_POST, "/v1/lobbies/%s/join" % c.uri_encode()))


func find_match() -> Dictionary:
	return _join_result(await _authed(HTTPClient.METHOD_POST, "/v1/matchmaking/find", {"region": "local"}))


func get_lobby(code: String) -> Dictionary:
	return await _authed(HTTPClient.METHOD_GET, "/v1/lobbies/%s" % clean_code(code).uri_encode())


## Frees our lobby slot (only has an effect while the session is still in the lobby).
func leave_lobby(code: String) -> Dictionary:
	if _token == "" or code == "":
		return {"ok": true, "data": {}, "error": "", "code": 204}   # never signed in: nothing to free
	return await _request(HTTPClient.METHOD_POST, "/v1/lobbies/%s/leave" % clean_code(code).uri_encode())


## Fire-and-forget leave that survives the calling screen being freed: the
## request runs on a temporary node parented to `host` (e.g. the app).
static func leave_detached(host: Node, code: String) -> void:
	if _token == "" or code == "" or host == null:
		return
	var bc := BackendClient.new()
	host.add_child(bc)
	await bc.leave_lobby(code)
	bc.queue_free()
