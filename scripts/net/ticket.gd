class_name JoinTicket
extends RefCounted
## Verifies backend-issued join tickets on the dedicated server.
## Format (see docs/BACKEND.md):  base64url_nopad(json) + "." + hex(hmac_sha256(secret, b64))
## payload = {"sid", "pid", "name", "exp", "owner"}


## Returns {"ok": true, "pid", "name", "owner"} or {"ok": false, "reason"}.
static func verify(ticket: String, secret: String, session_id: String) -> Dictionary:
	if ticket.length() < 16 or ticket.length() > 2048:
		return {"ok": false, "reason": "malformed ticket"}
	var parts := ticket.split(".")
	if parts.size() != 2:
		return {"ok": false, "reason": "malformed ticket"}
	var crypto := Crypto.new()
	var mac := crypto.hmac_digest(HashingContext.HASH_SHA256, secret.to_utf8_buffer(), parts[0].to_ascii_buffer())
	var given := parts[1].to_lower().hex_decode()
	if given.size() != mac.size() or not crypto.constant_time_compare(mac, given):
		return {"ok": false, "reason": "bad ticket signature"}
	var b64 := parts[0].replace("-", "+").replace("_", "/")
	while b64.length() % 4 != 0:
		b64 += "="
	var parsed: Variant = JSON.parse_string(Marshalls.base64_to_utf8(b64))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "malformed ticket"}
	var p: Dictionary = parsed
	if not (p.get("sid") is String and p.get("pid") is String and p.has("exp")):
		return {"ok": false, "reason": "malformed ticket"}
	if session_id != "" and p.sid != session_id:
		return {"ok": false, "reason": "ticket is for another session"}
	if float(p.exp) < Time.get_unix_time_from_system():
		return {"ok": false, "reason": "ticket expired"}
	return {"ok": true, "sid": String(p.sid), "pid": String(p.pid), "name": String(p.get("name", "Player")), "owner": bool(p.get("owner", false))}


## Test helper mirroring the backend implementation.
static func make(payload: Dictionary, secret: String) -> String:
	var b64 := Marshalls.utf8_to_base64(JSON.stringify(payload)).replace("+", "-").replace("/", "_").replace("=", "")
	var mac := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, secret.to_utf8_buffer(), b64.to_ascii_buffer())
	return b64 + "." + mac.hex_encode()
