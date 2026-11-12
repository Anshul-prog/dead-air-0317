"""ORM models. Timestamps are unix seconds (integers) so SQLite and PostgreSQL agree."""
from __future__ import annotations

from typing import Optional

from sqlalchemy import BigInteger, Boolean, ForeignKey, Integer, String, UniqueConstraint
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

STATE_LOBBY = "lobby"
STATE_IN_GAME = "in_game"
STATE_ENDED = "ended"


class Base(DeclarativeBase):
    pass


class Player(Base):
    __tablename__ = "players"

    id: Mapped[str] = mapped_column(String(36), primary_key=True)
    display_name: Mapped[str] = mapped_column(String(64))
    provider: Mapped[str] = mapped_column(String(16), default="guest")
    provider_uid: Mapped[Optional[str]] = mapped_column(String(128), nullable=True, index=True)
    created_at: Mapped[int] = mapped_column(BigInteger)


class GameSession(Base):
    __tablename__ = "sessions"

    id: Mapped[str] = mapped_column(String(36), primary_key=True)
    code: Mapped[str] = mapped_column(String(6), index=True)
    state: Mapped[str] = mapped_column(String(16), index=True, default=STATE_LOBBY)
    public: Mapped[bool] = mapped_column(Boolean, default=False)
    region: Mapped[str] = mapped_column(String(32), default="local")
    owner_id: Mapped[str] = mapped_column(String(36))
    host: Mapped[str] = mapped_column(String(255))
    port: Mapped[int] = mapped_column(Integer)
    created_at: Mapped[int] = mapped_column(BigInteger)
    last_heartbeat_at: Mapped[Optional[int]] = mapped_column(BigInteger, nullable=True)
    empty_since: Mapped[Optional[int]] = mapped_column(BigInteger, nullable=True)
    ended_at: Mapped[Optional[int]] = mapped_column(BigInteger, nullable=True)
    end_reason: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)


class SessionMember(Base):
    __tablename__ = "session_members"
    __table_args__ = (UniqueConstraint("session_id", "player_id", name="uq_session_player"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    session_id: Mapped[str] = mapped_column(
        String(36), ForeignKey("sessions.id", ondelete="CASCADE"), index=True
    )
    player_id: Mapped[str] = mapped_column(String(36), ForeignKey("players.id"), index=True)
    joined_at: Mapped[int] = mapped_column(BigInteger)
    last_ticket_at: Mapped[int] = mapped_column(BigInteger)
