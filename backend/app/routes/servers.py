"""Endpoints called by game servers (authenticated with X-Server-Key)."""
from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import select

from .. import services
from ..deps import AppContext, get_ctx, require_server_key
from ..models import STATE_ENDED, GameSession
from ..schemas import EndedIn, HeartbeatIn, OkOut

router = APIRouter(
    prefix="/v1/servers", tags=["servers"], dependencies=[Depends(require_server_key)]
)


def _load(s, session_id: str) -> GameSession:
    if len(session_id) > 64:
        raise HTTPException(404, "unknown session")
    sess = s.execute(
        select(GameSession).where(GameSession.id == session_id).with_for_update()
    ).scalars().first()
    if sess is None:
        raise HTTPException(404, "unknown session")
    return sess


@router.post("/{session_id}/heartbeat", response_model=OkOut)
def heartbeat(session_id: str, body: HeartbeatIn, ctx: AppContext = Depends(get_ctx)) -> OkOut:
    with ctx.lock, ctx.db.session() as s:
        sess = _load(s, session_id)
        if sess.state == STATE_ENDED:
            # tells a lingering server that it should shut down
            raise HTTPException(410, "session has ended")
        services.apply_heartbeat(s, ctx, sess, body.state, body.players, body.port)
    return OkOut()


@router.post("/{session_id}/ended", response_model=OkOut)
def ended(
    session_id: str, body: Optional[EndedIn] = None, ctx: AppContext = Depends(get_ctx)
) -> OkOut:
    reason = (body.reason if body else "") or "server_ended"
    with ctx.lock, ctx.db.session() as s:
        sess = _load(s, session_id)
        services.end_session(s, ctx, sess, reason)
    return OkOut()
