"""Shared application context and FastAPI dependencies (auth + rate limiting)."""
from __future__ import annotations

import hmac
import threading
from dataclasses import dataclass, field

from fastapi import Depends, HTTPException, Request

from .allocator import Allocator
from .db import Database
from .identity import IdentityProvider
from .models import Player
from .ratelimit import RateLimiter
from .settings import Settings
from .tickets import TicketError, verify_player_token

WINDOW = 60.0


@dataclass
class AppContext:
    settings: Settings
    db: Database
    allocator: Allocator
    limiter: RateLimiter
    identity: dict[str, IdentityProvider]
    # serializes session mutations (single backend process; see docs/SERVER_ADMIN.md)
    lock: threading.RLock = field(default_factory=threading.RLock)


@dataclass(frozen=True)
class PlayerInfo:
    id: str
    display_name: str


def get_ctx(request: Request) -> AppContext:
    return request.app.state.ctx


def client_ip(request: Request, settings: Settings) -> str:
    if settings.trust_proxy:
        forwarded = request.headers.get("x-forwarded-for")
        if forwarded:
            return forwarded.split(",")[0].strip()[:64]
    return request.client.host if request.client else "unknown"


def _limit(ctx: AppContext, key: str, limit: int) -> None:
    allowed, retry_after = ctx.limiter.hit(key, limit, WINDOW)
    if not allowed:
        raise HTTPException(
            429, "rate limit exceeded", headers={"Retry-After": str(retry_after)}
        )


def ip_rate_limit(request: Request, ctx: AppContext = Depends(get_ctx)) -> None:
    """General per-IP limit."""
    _limit(ctx, f"ip:{client_ip(request, ctx.settings)}", ctx.settings.rate_general)


def current_player(
    request: Request,
    ctx: AppContext = Depends(get_ctx),
    _: None = Depends(ip_rate_limit),
) -> PlayerInfo:
    """Require `Authorization: Bearer <player token>`; applies the general limits."""
    header = request.headers.get("authorization", "")
    scheme, _, token = header.partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        raise HTTPException(401, "missing bearer token", headers={"WWW-Authenticate": "Bearer"})
    try:
        player_id = verify_player_token(ctx.settings.ticket_secret, token.strip())
    except TicketError:
        raise HTTPException(401, "invalid or expired token", headers={"WWW-Authenticate": "Bearer"})
    with ctx.db.session() as s:
        player = s.get(Player, player_id)
        if player is None:
            raise HTTPException(401, "unknown player", headers={"WWW-Authenticate": "Bearer"})
        info = PlayerInfo(id=player.id, display_name=player.display_name)
    _limit(ctx, f"player:{info.id}", ctx.settings.rate_general)
    return info


def strict_player(
    request: Request,
    player: PlayerInfo = Depends(current_player),
    ctx: AppContext = Depends(get_ctx),
) -> PlayerInfo:
    """Stricter per-IP and per-player limit for create / join / find."""
    _limit(ctx, f"ip-strict:{client_ip(request, ctx.settings)}", ctx.settings.rate_strict)
    _limit(ctx, f"player-strict:{player.id}", ctx.settings.rate_strict)
    return player


def require_server_key(request: Request, ctx: AppContext = Depends(get_ctx)) -> None:
    """Game servers authenticate with X-Server-Key. Failed attempts are rate limited."""
    fail_key = f"server-auth-fail:{client_ip(request, ctx.settings)}"
    if ctx.limiter.count(fail_key, WINDOW) >= ctx.settings.rate_strict:
        raise HTTPException(429, "rate limit exceeded", headers={"Retry-After": "60"})
    supplied = request.headers.get("x-server-key", "")
    expected = ctx.settings.server_api_key
    if not supplied or not hmac.compare_digest(
        supplied.encode("utf-8"), expected.encode("utf-8")
    ):
        ctx.limiter.hit(fail_key, ctx.settings.rate_strict, WINDOW)
        raise HTTPException(401, "invalid server key")
