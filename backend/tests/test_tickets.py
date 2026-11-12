from __future__ import annotations

import base64
import hashlib
import hmac
import json
from pathlib import Path

import pytest

from app.tickets import (
    TicketError,
    make_player_token,
    make_ticket,
    verify_player_token,
    verify_ticket,
)

VECTOR = json.loads((Path(__file__).parent / "ticket_vector.json").read_text(encoding="utf-8"))

# The same vector, hard-coded, so an accidental regeneration of the JSON file is caught.
EXPECTED_TICKET = (
    "eyJzaWQiOiIxMTExMTExMS0yMjIyLTQzMzMtODQ0NC01NTU1NTU1NTU1NTUiLCJwaWQiOiJhYWFhYWFhYS1i"
    "YmJiLTRjY2MtOGRkZC1lZWVlZWVlZWVlZWUiLCJuYW1lIjoiUmFkaW8gSG9zdCIsImV4cCI6MjAwMDAwMDAw"
    "MCwib3duZXIiOnRydWV9.7fc0920d740b154bc1543d2ab07b4dda793f0cadb71ba798a126cf2f83de4f47"
)


def _make(v):
    p = v["payload"]
    return make_ticket(v["secret"], p["sid"], p["pid"], p["name"], p["exp"], p["owner"])


def test_fixed_vector_matches_file_and_literal():
    assert VECTOR["ticket"] == EXPECTED_TICKET
    assert _make(VECTOR) == EXPECTED_TICKET


@pytest.mark.parametrize("vector", [VECTOR, VECTOR["unicode_vector"]], ids=["ascii", "unicode"])
def test_vector_independent_recomputation(vector):
    """Recompute from the spec with nothing but the stdlib."""
    payload_json = vector["payload_json"].encode("utf-8")
    assert json.loads(payload_json) == vector["payload"]
    assert list(json.loads(payload_json)) == ["sid", "pid", "name", "exp", "owner"]
    payload_b64 = base64.urlsafe_b64encode(payload_json).decode("ascii").rstrip("=")
    assert "=" not in payload_b64
    assert payload_b64 == vector["payload_b64"]
    sig = hmac.new(
        vector["secret"].encode("utf-8"), payload_b64.encode("ascii"), hashlib.sha256
    ).hexdigest()
    assert sig == vector["sig"] == sig.lower()
    assert vector["ticket"] == payload_b64 + "." + sig
    assert _make(vector) == vector["ticket"]


def test_verify_vector():
    payload = verify_ticket(VECTOR["secret"], VECTOR["ticket"], now=1_900_000_000)
    assert payload == VECTOR["payload"]


def test_expired_ticket_rejected():
    with pytest.raises(TicketError, match="expired"):
        verify_ticket(VECTOR["secret"], VECTOR["ticket"], now=VECTOR["payload"]["exp"])


def test_wrong_secret_rejected():
    with pytest.raises(TicketError, match="bad signature"):
        verify_ticket("another-secret", VECTOR["ticket"], now=1_900_000_000)


def test_tampered_payload_rejected():
    forged = dict(VECTOR["payload"], owner=True, pid="someone-else")
    forged_b64 = (
        base64.urlsafe_b64encode(json.dumps(forged, separators=(",", ":")).encode())
        .decode()
        .rstrip("=")
    )
    with pytest.raises(TicketError, match="bad signature"):
        verify_ticket(VECTOR["secret"], forged_b64 + "." + VECTOR["sig"], now=1_900_000_000)


@pytest.mark.parametrize("bad", ["", "abc", "abc.", ".abc", "a.b.c", "é.é", "x" * 5000])
def test_malformed_rejected(bad):
    with pytest.raises(TicketError):
        verify_ticket(VECTOR["secret"], bad, now=1_900_000_000)


def test_player_token_roundtrip_and_domain_separation():
    token = make_player_token("s3cret", "player-1", 2_000_000_000)
    assert verify_player_token("s3cret", token, now=1_900_000_000) == "player-1"
    with pytest.raises(TicketError):
        verify_player_token("s3cret", token, now=2_000_000_001)
    # a player token is not a join ticket, and a join ticket is not a player token
    with pytest.raises(TicketError):
        verify_ticket("s3cret", token, now=1_900_000_000)
    ticket = make_ticket("s3cret", "sid", "player-1", "N", 2_000_000_000, False)
    with pytest.raises(TicketError):
        verify_player_token("s3cret", ticket, now=1_900_000_000)
