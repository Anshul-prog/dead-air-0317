"""Lobby / session business logic. All mutating functions must run while holding
ctx.lock (see deps.AppContext) inside one database transaction."""
from __future__ import annotations

import logging
import re
import secrets
import time
import uuid
from typing import Optional

from fastapi import HTTPException
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .allocator import AllocationError
from .models import (
    STATE_ENDED,
    STATE_IN_GAME,
    STATE_LOBBY,
    GameSession,
    Player,
    SessionMember,
)
from .settings import MAX_PLAYERS
from .tickets import make_ticket

log = logging.getLogger("deadair.sessions")

CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
CODE_LENGTH = 6
_CODE_RE = re.compile(f"^[{CODE_ALPHABET}]{{{CODE_LENGTH}}}$")
# a lobby member the server has not seen this long after their last ticket loses the slot
SLOT_GRACE = 30


def now_ts() -> int:
    return int(time.time())


def normalize_code(code: str) -> Optional[str]:
    code = code.strip().upper()
    return code if _CODE_RE.match(code) else None


# ---------------------------------------------------------------- lookups
def _generate_code(s: Session) -> str:
    for _ in range(64):
        code = "".join(secrets.choice(CODE_ALPHABET) for _ in range(CODE_LENGTH))
        taken = s.execute(
            select(GameSession.id).where(GameSession.code == code, GameSession.state != STATE_ENDED)
        ).first()
        if not taken:
            return code
    raise HTTPException(503, "could not allocate an invitation code")


def find_by_code(s: Session, raw_code: str, allow_ended: bool = False) -> GameSession:
    """Case-insensitive lookup. 404 unknown, 410 ended (unless allow_ended)."""
    code = normalize_code(raw_code)
    if code is None:
        raise HTTPException(404, "unknown lobby code")
    live = s.execute(
        select(GameSession)
        .where(GameSession.code == code, GameSession.state != STATE_ENDED)
        .with_for_update()
    ).scalars().first()
    if live is not None:
        return live
    ended = s.execute(
        select(GameSession)
        .where(GameSession.code == code)
        .order_by(GameSession.created_at.desc())
    ).scalars().first()
    if ended is None:
        raise HTTPException(404, "unknown lobby code")
    if allow_ended:
        return ended
    raise HTTPException(410, "session has ended")


def member_count(s: Session, session_id: str) -> int:
    return s.execute(
        select(func.count(SessionMember.id)).where(SessionMember.session_id == session_id)
    ).scalar_one()


def _get_member(s: Session, session_id: str, player_id: str) -> Optional[SessionMember]:
    return s.execute(
        select(SessionMember).where(
            SessionMember.session_id == session_id, SessionMember.player_id == player_id
        )
    ).scalars().first()


# ---------------------------------------------------------------- membership
def _add_member(s: Session, sess: GameSession, player_id: str, now: int) -> SessionMember:
    member = SessionMember(
        session_id=sess.id, player_id=player_id, joined_at=now, last_ticket_at=now
    )
    s.add(member)
    s.flush()
    if sess.last_heartbeat_at is None:
        # until the server reports who is connected, membership decides emptiness
        sess.empty_since = None
    return member


def _remove_member(s: Session, sess: GameSession, player_id: str, now: int) -> None:
    member = _get_member(s, sess.id, player_id)
    if member is None:
        return
    s.delete(member)
    s.flush()
    remaining = s.execute(
        select(SessionMember)
        .where(SessionMember.session_id == sess.id)
        .order_by(SessionMember.joined_at, SessionMember.id)
    ).scalars().all()
    if not remaining:
        if sess.empty_since is None:
            sess.empty_since = now
    elif sess.owner_id == player_id:
        sess.owner_id = remaining[0].player_id


def _leave_other_lobbies(s: Session, player_id: str, keep_session_id: str, now: int) -> None:
    """A player holds at most one lobby slot; in-game memberships are kept for reconnect."""
    others = s.execute(
        select(GameSession)
        .join(SessionMember, SessionMember.session_id == GameSession.id)
        .where(
            SessionMember.player_id == player_id,
            GameSession.state == STATE_LOBBY,
            GameSession.id != keep_session_id,
        )
    ).scalars().all()
    for other in others:
        _remove_member(s, other, player_id, now)


def _issue(ctx, sess: GameSession, player, member: SessionMember, now: int) -> dict:
    exp = now + ctx.settings.ticket_ttl
    is_owner = sess.owner_id == player.id
    member.last_ticket_at = now
    ticket = make_ticket(
        ctx.settings.ticket_secret, sess.id, player.id, player.display_name, exp, is_owner
    )
    return {
        "code": sess.code,
        "session_id": sess.id,
        "host": sess.host,
        "port": sess.port,
        "ticket": ticket,
        "ticket_expires_at": exp,
        "is_owner": is_owner,
    }


# ---------------------------------------------------------------- operations
def create_session(s: Session, ctx, player, public: bool, region: str) -> dict:
    now = now_ts()
    sess = GameSession(
        id=str(uuid.uuid4()),
        code=_generate_code(s),
        state=STATE_LOBBY,
        public=public,
        region=region,
        owner_id=player.id,
        host="",
        port=0,
        created_at=now,
    )
    try:
        sess.host, sess.port = ctx.allocator.allocate(sess)
    except AllocationError as exc:
        raise HTTPException(503, "no game server capacity available") from exc
    try:
        s.add(sess)
        s.flush()
        member = _add_member(s, sess, player.id, now)
        _leave_other_lobbies(s, player.id, sess.id, now)
        result = _issue(ctx, sess, player, member, now)
        s.flush()
    except Exception:
        ctx.allocator.release(sess)
        raise
    log.info("session %s created (code %s, public=%s, port %s)", sess.id, sess.code, public, sess.port)
    return result


def join_session(s: Session, ctx, player, sess: GameSession) -> dict:
    now = now_ts()
    if sess.state == STATE_ENDED:
        raise HTTPException(410, "session has ended")
    member = _get_member(s, sess.id, player.id)
    if member is None:
        if sess.state == STATE_IN_GAME:
            raise HTTPException(403, "match already in progress")
        if member_count(s, sess.id) >= MAX_PLAYERS:
            raise HTTPException(409, "lobby is full")
        member = _add_member(s, sess, player.id, now)
        if member_count(s, sess.id) == 1:
            sess.owner_id = player.id  # joined an abandoned lobby
    # existing members always get a fresh ticket (reconnect path, even in_game)
    _leave_other_lobbies(s, player.id, sess.id, now)
    return _issue(ctx, sess, player, member, now)


def leave_session(s: Session, ctx, player, sess: GameSession) -> None:
    if sess.state == STATE_LOBBY:
        _remove_member(s, sess, player.id, now_ts())


def find_match(s: Session, ctx, player, region: str) -> dict:
    count = func.count(SessionMember.id)
    rows = s.execute(
        select(GameSession, count)
        .outerjoin(SessionMember, SessionMember.session_id == GameSession.id)
        .where(GameSession.public.is_(True), GameSession.state == STATE_LOBBY)
        .group_by(GameSession.id)
    ).all()
    mine = {
        sid
        for (sid,) in s.execute(
            select(SessionMember.session_id).where(SessionMember.player_id == player.id)
        ).all()
    }
    candidates = [
        (sess, n) for sess, n in rows if sess.id in mine or n < MAX_PLAYERS
    ]
    if candidates:
        # already a member first, then fullest, then same region, then oldest
        candidates.sort(
            key=lambda r: (r[0].id not in mine, -r[1], r[0].region != region, r[0].created_at)
        )
        return join_session(s, ctx, player, candidates[0][0])
    return create_session(s, ctx, player, public=True, region=region)


def end_session(s: Session, ctx, sess: GameSession, reason: str, now: Optional[int] = None) -> bool:
    """Mark ended, release the port, terminate the process. Idempotent."""
    if sess.state == STATE_ENDED:
        return False
    sess.state = STATE_ENDED
    sess.ended_at = now_ts() if now is None else now
    sess.end_reason = _clean_reason(reason)
    try:
        ctx.allocator.release(sess)
    except Exception:  # never let cleanup failures keep a session alive
        log.exception("allocator release failed for session %s", sess.id)
    log.info("session %s ended (%s)", sess.id, sess.end_reason)
    return True


def _clean_reason(reason: str) -> str:
    cleaned = "".join(ch for ch in reason if ch.isprintable())[:64].strip()
    return cleaned or "unspecified"


def apply_heartbeat(
    s: Session, ctx, sess: GameSession, state: str, players: list[str], port: int
) -> None:
    now = now_ts()
    sess.last_heartbeat_at = now
    if port != sess.port:
        log.warning("session %s heartbeat reports port %s, allocated %s", sess.id, port, sess.port)
    if state == STATE_ENDED:
        end_session(s, ctx, sess, "server_reported_ended", now)
        return
    sess.state = state
    connected = set(players)
    if connected:
        sess.empty_since = None
    elif sess.empty_since is None:
        sess.empty_since = now

    members = s.execute(
        select(SessionMember).where(SessionMember.session_id == sess.id)
    ).scalars().all()
    member_ids = {m.player_id for m in members}
    if state == STATE_LOBBY:
        # free slots held by players who got a ticket but never showed up / vanished
        stale_after = ctx.settings.ticket_ttl + SLOT_GRACE
        for m in members:
            if m.player_id not in connected and now - m.last_ticket_at > stale_after:
                _remove_member_keep_empty(s, sess, m.player_id, now)
                member_ids.discard(m.player_id)
    # the game server is authoritative about who is actually connected
    for pid in sorted(connected - member_ids):
        if len(member_ids) >= MAX_PLAYERS:
            break
        if s.get(Player, pid) is not None:
            s.add(SessionMember(session_id=sess.id, player_id=pid, joined_at=now, last_ticket_at=now))
            member_ids.add(pid)
    if member_ids and sess.owner_id not in member_ids:
        sess.owner_id = sorted(member_ids)[0]


def _remove_member_keep_empty(s: Session, sess: GameSession, player_id: str, now: int) -> None:
    empty_before = sess.empty_since
    _remove_member(s, sess, player_id, now)
    # emptiness is driven by the heartbeat's player list here, not by membership
    sess.empty_since = empty_before
