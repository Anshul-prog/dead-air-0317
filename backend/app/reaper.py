"""Background reaper: ends dead / stale / abandoned / over-age sessions and
releases their ports and processes."""
from __future__ import annotations

import asyncio
import logging
from typing import Optional

from sqlalchemy import delete, select

from .models import STATE_ENDED, GameSession, SessionMember
from .services import end_session, now_ts

log = logging.getLogger("deadair.reaper")


def reap_reason(ctx, sess: GameSession, now: int) -> Optional[str]:
    cfg = ctx.settings
    if now - sess.created_at > cfg.max_session_age:
        return "max_age_exceeded"
    if not ctx.allocator.is_alive(sess):
        return "server_process_died"
    if sess.last_heartbeat_at is not None:
        if now - sess.last_heartbeat_at > cfg.heartbeat_timeout:
            return "heartbeat_timeout"
    elif ctx.allocator.expects_heartbeat:
        if now - sess.created_at > cfg.server_startup_timeout:
            return "server_never_reported"
    if sess.empty_since is not None and now - sess.empty_since > cfg.empty_lobby_timeout:
        return "empty_timeout"
    return None


def reap_once(ctx, now: Optional[int] = None) -> list[tuple[str, str]]:
    """One reaper pass. Returns [(session_id, reason), ...] for sessions it ended."""
    now = now_ts() if now is None else now
    ended: list[tuple[str, str]] = []
    with ctx.lock:
        with ctx.db.session() as s:
            live = s.execute(
                select(GameSession).where(GameSession.state != STATE_ENDED)
            ).scalars().all()
            for sess in live:
                reason = reap_reason(ctx, sess, now)
                if reason and end_session(s, ctx, sess, reason, now):
                    ended.append((sess.id, reason))
            # forget long-ended sessions
            cutoff = now - ctx.settings.ended_retention
            old = s.execute(
                select(GameSession.id).where(
                    GameSession.state == STATE_ENDED, GameSession.ended_at < cutoff
                )
            ).scalars().all()
            if old:
                s.execute(delete(SessionMember).where(SessionMember.session_id.in_(old)))
                s.execute(delete(GameSession).where(GameSession.id.in_(old)))
    ctx.limiter.prune()
    return ended


class Reaper:
    def __init__(self, ctx) -> None:
        self.ctx = ctx
        self._task: Optional[asyncio.Task] = None

    def start(self) -> None:
        self._task = asyncio.create_task(self._run(), name="deadair-reaper")

    async def stop(self) -> None:
        if self._task is None:
            return
        self._task.cancel()
        try:
            await self._task
        except asyncio.CancelledError:
            pass
        self._task = None

    async def _run(self) -> None:
        while True:
            try:
                await asyncio.to_thread(reap_once, self.ctx)
            except asyncio.CancelledError:
                raise
            except Exception:
                log.exception("reaper pass failed")
            await asyncio.sleep(self.ctx.settings.reaper_interval)
