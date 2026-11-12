from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, Response

from .. import services
from ..deps import AppContext, PlayerInfo, current_player, get_ctx, strict_player
from ..schemas import CreateLobbyIn, LobbyInfo, LobbyJoin
from ..settings import MAX_PLAYERS

router = APIRouter(prefix="/v1/lobbies", tags=["lobbies"])


@router.post("", response_model=LobbyJoin)
def create_lobby(
    body: Optional[CreateLobbyIn] = None,
    player: PlayerInfo = Depends(strict_player),
    ctx: AppContext = Depends(get_ctx),
) -> dict:
    body = body or CreateLobbyIn()
    with ctx.lock, ctx.db.session() as s:
        return services.create_session(s, ctx, player, body.public, body.region)


@router.post("/{code}/join", response_model=LobbyJoin)
def join_lobby(
    code: str,
    player: PlayerInfo = Depends(strict_player),
    ctx: AppContext = Depends(get_ctx),
) -> dict:
    with ctx.lock, ctx.db.session() as s:
        sess = services.find_by_code(s, code)
        return services.join_session(s, ctx, player, sess)


@router.get("/{code}", response_model=LobbyInfo)
def get_lobby(
    code: str,
    player: PlayerInfo = Depends(current_player),
    ctx: AppContext = Depends(get_ctx),
) -> LobbyInfo:
    with ctx.db.session() as s:
        sess = services.find_by_code(s, code, allow_ended=True)
        return LobbyInfo(
            code=sess.code,
            state=sess.state,
            public=sess.public,
            region=sess.region,
            player_count=services.member_count(s, sess.id),
            max_players=MAX_PLAYERS,
        )


@router.post("/{code}/leave", status_code=204, response_class=Response)
def leave_lobby(
    code: str,
    player: PlayerInfo = Depends(current_player),
    ctx: AppContext = Depends(get_ctx),
) -> Response:
    with ctx.lock, ctx.db.session() as s:
        sess = services.find_by_code(s, code, allow_ended=True)
        services.leave_session(s, ctx, player, sess)
    return Response(status_code=204)
