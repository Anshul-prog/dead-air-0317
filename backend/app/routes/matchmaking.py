from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends

from .. import services
from ..deps import AppContext, PlayerInfo, get_ctx, strict_player
from ..schemas import FindMatchIn, LobbyJoin

router = APIRouter(prefix="/v1/matchmaking", tags=["matchmaking"])


@router.post("/find", response_model=LobbyJoin)
def find_match(
    body: Optional[FindMatchIn] = None,
    player: PlayerInfo = Depends(strict_player),
    ctx: AppContext = Depends(get_ctx),
) -> dict:
    body = body or FindMatchIn()
    with ctx.lock, ctx.db.session() as s:
        return services.find_match(s, ctx, player, body.region)
