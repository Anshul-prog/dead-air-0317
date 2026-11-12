"""Request / response models (pydantic)."""
from __future__ import annotations

import re
from typing import Literal

from pydantic import BaseModel, Field, field_validator

from .identity import sanitize_display_name

_REGION_RE = re.compile(r"^[a-z0-9_-]{1,32}$")
_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,64}$")


def _region(value: str) -> str:
    value = value.strip().lower()
    if not _REGION_RE.match(value):
        raise ValueError("region must be 1-32 chars of a-z, 0-9, '_' or '-'")
    return value


class GuestAuthIn(BaseModel):
    display_name: str = Field(min_length=1, max_length=64)

    @field_validator("display_name")
    @classmethod
    def _name(cls, v: str) -> str:
        return sanitize_display_name(v)


class GuestAuthOut(BaseModel):
    player_id: str
    token: str


class CreateLobbyIn(BaseModel):
    public: bool = False
    region: str = Field(default="local", max_length=32)

    _v_region = field_validator("region")(_region)


class FindMatchIn(BaseModel):
    region: str = Field(default="local", max_length=32)

    _v_region = field_validator("region")(_region)


class LobbyJoin(BaseModel):
    code: str
    session_id: str
    host: str
    port: int
    ticket: str
    ticket_expires_at: int
    is_owner: bool


class LobbyInfo(BaseModel):
    code: str
    state: str
    public: bool
    region: str
    player_count: int
    max_players: int = 4


class HeartbeatIn(BaseModel):
    state: Literal["lobby", "in_game", "ended"]
    players: list[str] = Field(default_factory=list, max_length=16)
    port: int = Field(ge=1, le=65535)

    @field_validator("players")
    @classmethod
    def _players(cls, v: list[str]) -> list[str]:
        for pid in v:
            if not _ID_RE.match(pid):
                raise ValueError("invalid player id")
        return v


class EndedIn(BaseModel):
    reason: str = Field(default="", max_length=200)


class OkOut(BaseModel):
    ok: bool = True
