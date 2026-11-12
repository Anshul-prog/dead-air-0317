"""Identity adapters.

An IdentityProvider turns platform credentials into a verified Identity. The
rest of the backend only ever sees `Identity`, so adding Steam / Epic later
means implementing one class here and registering it in `build_providers`
(plus one small route in routes/auth.py) - nothing else changes.

Implemented:      GuestIdentityProvider
NOT IMPLEMENTED:  SteamIdentityProvider, EpicIdentityProvider (documented stubs)
"""
from __future__ import annotations

import re
import unicodedata
from abc import ABC, abstractmethod
from dataclasses import dataclass
from typing import Any, Mapping, Optional

DISPLAY_NAME_MIN = 1
DISPLAY_NAME_MAX = 20
_EXTRA_NAME_CHARS = set(" _-.")
_WS = re.compile(r"\s+")


def sanitize_display_name(raw: str) -> str:
    """Normalize a display name: NFKC, keep only letters / digits / space / _ - .,
    collapse whitespace, trim. Raises ValueError if the result is not 1-20 chars."""
    if not isinstance(raw, str):
        raise ValueError("display_name must be a string")
    text = unicodedata.normalize("NFKC", raw)
    text = _WS.sub(" ", text)
    kept = []
    for ch in text:
        if ch in _EXTRA_NAME_CHARS:
            kept.append(ch)
            continue
        cat = unicodedata.category(ch)
        if cat[0] == "L" or cat == "Nd":
            kept.append(ch)
    text = _WS.sub(" ", "".join(kept)).strip()
    if not (DISPLAY_NAME_MIN <= len(text) <= DISPLAY_NAME_MAX):
        raise ValueError(
            f"display_name must be {DISPLAY_NAME_MIN}-{DISPLAY_NAME_MAX} characters "
            "(letters, digits, space, '_', '-', '.')"
        )
    return text


@dataclass(frozen=True)
class Identity:
    provider: str
    provider_uid: Optional[str]  # stable platform account id; None for guests
    display_name: str


class IdentityProvider(ABC):
    name: str = ""

    @abstractmethod
    def authenticate(self, credentials: Mapping[str, Any]) -> Identity:
        """Verify credentials and return an Identity. Raise ValueError on bad input."""


class GuestIdentityProvider(IdentityProvider):
    """Anonymous guests: no verification, a fresh player id per authentication."""

    name = "guest"

    def authenticate(self, credentials: Mapping[str, Any]) -> Identity:
        return Identity(
            provider=self.name,
            provider_uid=None,
            display_name=sanitize_display_name(credentials.get("display_name", "")),
        )


class SteamIdentityProvider(IdentityProvider):
    """NOT IMPLEMENTED - stub.

    To implement: the client obtains a session ticket (GetAuthTicketForWebApi) and
    sends it as credentials["ticket"]; verify it server-side against Steam Web API
    ISteamUserAuth/AuthenticateUserTicket with the publisher key and app id, then
    return Identity("steam", <steamid64>, <persona name, sanitized>).
    """

    name = "steam"

    def authenticate(self, credentials: Mapping[str, Any]) -> Identity:
        raise NotImplementedError("Steam identity is not implemented")


class EpicIdentityProvider(IdentityProvider):
    """NOT IMPLEMENTED - stub.

    To implement: the client sends its EOS Connect / Auth id token (JWT) as
    credentials["id_token"]; verify signature against the Epic JWKS, check
    issuer / audience (client id) / expiry, then return
    Identity("epic", <product user id>, <display name, sanitized>).
    """

    name = "epic"

    def authenticate(self, credentials: Mapping[str, Any]) -> Identity:
        raise NotImplementedError("Epic Online Services identity is not implemented")


def build_providers() -> dict[str, IdentityProvider]:
    providers: list[IdentityProvider] = [
        GuestIdentityProvider(),
        SteamIdentityProvider(),
        EpicIdentityProvider(),
    ]
    return {p.name: p for p in providers}
