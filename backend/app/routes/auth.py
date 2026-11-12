from __future__ import annotations

import uuid

from fastapi import APIRouter, Depends

from ..deps import AppContext, get_ctx, ip_rate_limit
from ..models import Player
from ..schemas import GuestAuthIn, GuestAuthOut
from ..services import now_ts
from ..settings import PLAYER_TOKEN_TTL
from ..tickets import make_player_token

router = APIRouter(prefix="/v1/auth", tags=["auth"])


@router.post("/guest", response_model=GuestAuthOut, dependencies=[Depends(ip_rate_limit)])
def auth_guest(body: GuestAuthIn, ctx: AppContext = Depends(get_ctx)) -> GuestAuthOut:
    # body.display_name is already sanitized by the schema; the provider is the
    # single place that turns credentials into an Identity.
    identity = ctx.identity["guest"].authenticate({"display_name": body.display_name})
    now = now_ts()
    player = Player(
        id=str(uuid.uuid4()),
        display_name=identity.display_name,
        provider=identity.provider,
        provider_uid=identity.provider_uid,
        created_at=now,
    )
    with ctx.db.session() as s:
        s.add(player)
    token = make_player_token(ctx.settings.ticket_secret, player.id, now + PLAYER_TOKEN_TTL)
    return GuestAuthOut(player_id=player.id, token=token)
