"""Join tickets and player tokens (HMAC-SHA256).

JOIN TICKET (verified by the Godot game server with the same secret):

    payload_json = compact UTF-8 JSON of
                   {"sid": session_id, "pid": player_id, "name": display_name,
                    "exp": <unix seconds int>, "owner": bool}
    payload_b64  = base64 urlsafe(payload_json) WITHOUT '=' padding
    sig          = lowercase hex HMAC-SHA256(key = secret utf-8 bytes,
                                             message = payload_b64 ascii bytes)
    ticket       = payload_b64 + "." + sig

PLAYER TOKEN (backend-only, never sent to a game server) has the same shape but
is signed over b"player." + payload_b64, so a player token can never be
replayed as a join ticket and vice versa.
"""
from __future__ import annotations

import base64
import binascii
import hashlib
import hmac
import json
import time
from typing import Any, Optional

_PLAYER_CONTEXT = b"player."


class TicketError(ValueError):
    """Ticket / token is malformed, has a bad signature, or is expired."""


def b64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def b64url_decode(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def encode_payload(payload: dict[str, Any]) -> str:
    raw = json.dumps(payload, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    return b64url_encode(raw)


def sign(secret: str, payload_b64: str, context: bytes = b"") -> str:
    return hmac.new(
        secret.encode("utf-8"), context + payload_b64.encode("ascii"), hashlib.sha256
    ).hexdigest()


def _seal(secret: str, payload: dict[str, Any], context: bytes = b"") -> str:
    payload_b64 = encode_payload(payload)
    return payload_b64 + "." + sign(secret, payload_b64, context)


def _open(secret: str, token: str, context: bytes, now: Optional[float]) -> dict[str, Any]:
    if not isinstance(token, str) or len(token) > 4096:
        raise TicketError("malformed")
    payload_b64, sep, sig = token.partition(".")
    if not sep or not payload_b64 or not sig:
        raise TicketError("malformed")
    try:
        expected = sign(secret, payload_b64, context)
    except UnicodeEncodeError as exc:
        raise TicketError("malformed") from exc
    # constant-time comparison
    if not hmac.compare_digest(expected.encode("ascii"), sig.encode("utf-8")):
        raise TicketError("bad signature")
    try:
        payload = json.loads(b64url_decode(payload_b64).decode("utf-8"))
    except (ValueError, binascii.Error) as exc:
        raise TicketError("malformed") from exc
    if not isinstance(payload, dict):
        raise TicketError("malformed")
    exp = payload.get("exp")
    if not isinstance(exp, int) or isinstance(exp, bool):
        raise TicketError("malformed")
    if (time.time() if now is None else now) >= exp:
        raise TicketError("expired")
    return payload


def make_ticket(
    secret: str, session_id: str, player_id: str, name: str, exp: int, owner: bool
) -> str:
    """Build a join ticket. Key order is fixed: sid, pid, name, exp, owner."""
    payload = {
        "sid": session_id,
        "pid": player_id,
        "name": name,
        "exp": int(exp),
        "owner": bool(owner),
    }
    return _seal(secret, payload)


def verify_ticket(secret: str, ticket: str, now: Optional[float] = None) -> dict[str, Any]:
    """Return the ticket payload, or raise TicketError."""
    payload = _open(secret, ticket, b"", now)
    if not (
        isinstance(payload.get("sid"), str)
        and isinstance(payload.get("pid"), str)
        and isinstance(payload.get("name"), str)
        and isinstance(payload.get("owner"), bool)
    ):
        raise TicketError("malformed")
    return payload


def make_player_token(secret: str, player_id: str, exp: int) -> str:
    return _seal(secret, {"pid": player_id, "exp": int(exp), "typ": "player"}, _PLAYER_CONTEXT)


def verify_player_token(secret: str, token: str, now: Optional[float] = None) -> str:
    """Return the player_id, or raise TicketError."""
    payload = _open(secret, token, _PLAYER_CONTEXT, now)
    if payload.get("typ") != "player" or not isinstance(payload.get("pid"), str):
        raise TicketError("malformed")
    return payload["pid"]
