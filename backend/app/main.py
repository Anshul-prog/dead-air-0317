"""FastAPI application factory.

Run (dev):  uvicorn app.main:app --host 127.0.0.1 --port 8317
Always run exactly ONE worker process: the port pool, child processes, rate
limiter and session lock live in memory.
"""
from __future__ import annotations

import logging
from contextlib import asynccontextmanager
from typing import Optional

from fastapi import FastAPI
from sqlalchemy import select

from . import __version__
from .allocator import Allocator, build_allocator
from .db import Database
from .deps import AppContext
from .identity import build_providers
from .models import STATE_ENDED, GameSession
from .ratelimit import RateLimiter
from .reaper import Reaper
from .routes import auth, lobbies, matchmaking, servers
from .services import end_session
from .settings import Settings, load_settings

log = logging.getLogger("deadair")


def create_app(
    settings: Optional[Settings] = None, allocator: Optional[Allocator] = None
) -> FastAPI:
    settings = settings or load_settings()
    ctx = AppContext(
        settings=settings,
        db=Database(settings.database_url),
        allocator=allocator or build_allocator(settings),
        limiter=RateLimiter(),
        identity=build_providers(),
    )

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        ctx.db.create_all()
        # sessions that survived a backend restart keep their ports reserved
        with ctx.db.session() as s:
            for sess in s.execute(
                select(GameSession).where(GameSession.state != STATE_ENDED)
            ).scalars():
                ctx.allocator.adopt(sess.id, sess.host, sess.port)
        reaper = Reaper(ctx)
        if settings.reaper_enabled:
            reaper.start()
        log.info(
            "backend %s started (env=%s, allocator=%s)",
            __version__, settings.env, settings.allocator,
        )
        try:
            yield
        finally:
            await reaper.stop()
            # clean shutdown: terminate every child game server we started
            stopped = ctx.allocator.shutdown()
            if stopped:
                with ctx.lock, ctx.db.session() as s:
                    for sess in s.execute(
                        select(GameSession).where(GameSession.id.in_(stopped))
                    ).scalars():
                        end_session(s, ctx, sess, "backend_shutdown")
            ctx.db.dispose()

    docs = not settings.is_production
    app = FastAPI(
        title="DEAD AIR: 03:17 backend",
        version=__version__,
        lifespan=lifespan,
        docs_url="/docs" if docs else None,
        redoc_url=None,
        openapi_url="/openapi.json" if docs else None,
    )
    app.state.ctx = ctx

    # CORS is disabled unless origins are explicitly configured (game clients are not browsers)
    if settings.cors_origins:
        from fastapi.middleware.cors import CORSMiddleware

        app.add_middleware(
            CORSMiddleware,
            allow_origins=list(settings.cors_origins),
            allow_methods=["GET", "POST"],
            allow_headers=["Authorization", "Content-Type"],
        )

    @app.get("/health", tags=["meta"])
    def health() -> dict:
        return {"status": "ok", "version": __version__}

    app.include_router(auth.router)
    app.include_router(lobbies.router)
    app.include_router(matchmaking.router)
    app.include_router(servers.router)
    return app


def __getattr__(name: str):
    # `app` is built lazily so importing this module (e.g. in tests) has no side effects
    if name == "app":
        global app
        if not logging.getLogger().handlers:
            logging.basicConfig(
                level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s"
            )
        app = create_app()
        return app
    raise AttributeError(name)
