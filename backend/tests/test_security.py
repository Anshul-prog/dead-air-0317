from __future__ import annotations

import pytest

from app.identity import (
    EpicIdentityProvider,
    GuestIdentityProvider,
    SteamIdentityProvider,
    build_providers,
    sanitize_display_name,
)
from app.ratelimit import RateLimiter
from app.settings import (
    DEFAULT_SERVER_API_KEY,
    DEFAULT_TICKET_SECRET,
    ConfigError,
    load_settings,
)

from conftest import Guest

STRONG_A = "a" * 20 + "0123456789abcdef0123"
STRONG_B = "b" * 20 + "0123456789abcdef0123"


# ------------------------------------------------------------------ rate limiting
def test_rate_limiter_window():
    rl = RateLimiter()
    assert [rl.hit("k", 3, 60, now=t)[0] for t in (0, 1, 2, 3)] == [True, True, True, False]
    allowed, retry = rl.hit("k", 3, 60, now=10)
    assert not allowed and retry == 50
    assert rl.hit("k", 3, 60, now=60.5)[0] is True  # oldest hit expired
    assert rl.hit("other", 3, 60, now=3)[0] is True  # keys are independent
    rl.prune(now=1000)
    assert rl.count("k", now=1000) == 0


def test_strict_rate_limit_on_create_join_find(app_factory):
    client = app_factory(DEADAIR_RATE_STRICT=10)
    g = Guest(client, "Spammer")
    codes = []
    for i in range(12):
        if i % 3 == 0:
            codes.append(g.post("/v1/lobbies", {}).status_code)
        elif i % 3 == 1:
            codes.append(g.post("/v1/matchmaking/find", {}).status_code)
        else:
            codes.append(g.post("/v1/lobbies/ZZZZZZ/join").status_code)
    assert all(c in (200, 404) for c in codes[:10]), codes
    assert codes[10:] == [429, 429]
    r = g.post("/v1/lobbies", {})
    assert r.status_code == 429
    assert int(r.headers["Retry-After"]) >= 1
    # cheaper endpoints are not affected by the strict bucket
    assert g.get("/v1/lobbies/ZZZZZZ").status_code == 404


def test_strict_rate_limit_is_per_player_and_per_ip(app_factory):
    client = app_factory(DEADAIR_RATE_STRICT=2)
    a = Guest(client, "A")
    assert [a.post("/v1/lobbies", {}).status_code for _ in range(3)] == [200, 200, 429]
    # a different player from the same IP is still blocked by the per-IP bucket
    assert Guest(client, "B").post("/v1/lobbies", {}).status_code == 429


def test_per_player_limit_applies_across_ips(app_factory):
    client = app_factory(DEADAIR_RATE_STRICT=2, DEADAIR_TRUST_PROXY=1)
    a = Guest(client, "A")
    codes = [
        client.post(
            "/v1/lobbies", json={}, headers={**a.headers, "X-Forwarded-For": f"10.0.0.{i}"}
        ).status_code
        for i in range(3)
    ]
    assert codes == [200, 200, 429]


def test_general_rate_limit_30_per_minute(app_factory):
    client = app_factory(DEADAIR_RATE_GENERAL=30)
    codes = [
        client.post("/v1/auth/guest", json={"display_name": "Flood"}).status_code
        for _ in range(32)
    ]
    assert codes[:30] == [200] * 30
    assert codes[30:] == [429, 429]
    assert client.get("/health").status_code == 200  # health is exempt


def test_default_limits_are_30_and_10(tmp_path):
    s = load_settings({"DATABASE_URL": "sqlite:///x.db"})
    assert (s.rate_general, s.rate_strict) == (30, 10)
    assert (s.ticket_ttl, s.heartbeat_timeout, s.empty_lobby_timeout, s.max_session_age) == (
        60, 30, 300, 4 * 3600,
    )
    assert (s.port_min, s.port_max, s.public_host) == (24500, 24599, "127.0.0.1")
    assert s.allocator == "local" and s.database_url == "sqlite:///x.db"
    assert s.backend_url == "http://127.0.0.1:8317"
    assert s.cors_origins == ()


# ------------------------------------------------------------------ production guard
def test_production_refuses_default_secrets():
    with pytest.raises(ConfigError, match="DEADAIR_TICKET_SECRET"):
        load_settings({"DEADAIR_ENV": "production"})
    with pytest.raises(ConfigError, match="DEADAIR_TICKET_SECRET"):
        load_settings({
            "DEADAIR_ENV": "production",
            "DEADAIR_TICKET_SECRET": DEFAULT_TICKET_SECRET,
            "DEADAIR_SERVER_API_KEY": STRONG_B,
        })
    with pytest.raises(ConfigError, match="DEADAIR_SERVER_API_KEY"):
        load_settings({
            "DEADAIR_ENV": "production",
            "DEADAIR_TICKET_SECRET": STRONG_A,
            "DEADAIR_SERVER_API_KEY": DEFAULT_SERVER_API_KEY,
        })
    with pytest.raises(ConfigError, match="at least"):
        load_settings({
            "DEADAIR_ENV": "production",
            "DEADAIR_TICKET_SECRET": "short",
            "DEADAIR_SERVER_API_KEY": STRONG_B,
        })
    with pytest.raises(ConfigError, match="must differ"):
        load_settings({
            "DEADAIR_ENV": "production",
            "DEADAIR_TICKET_SECRET": STRONG_A,
            "DEADAIR_SERVER_API_KEY": STRONG_A,
        })


def test_production_refuses_to_build_app_with_default_secret(monkeypatch, tmp_path):
    """The real startup path (app.main:app -> create_app -> load_settings from os.environ)."""
    import app.main as main

    monkeypatch.setenv("DEADAIR_ENV", "production")
    monkeypatch.setenv("DEADAIR_ENV_FILE", str(tmp_path / "missing.env"))
    monkeypatch.delenv("DEADAIR_TICKET_SECRET", raising=False)
    monkeypatch.delenv("DEADAIR_SERVER_API_KEY", raising=False)
    with pytest.raises(ConfigError, match="Refusing to start"):
        main.create_app()


def test_production_accepts_strong_secrets_and_error_does_not_leak_them():
    s = load_settings({
        "DEADAIR_ENV": "production",
        "DEADAIR_TICKET_SECRET": STRONG_A,
        "DEADAIR_SERVER_API_KEY": STRONG_B,
        "DEADAIR_ALLOCATOR": "static",
        "DEADAIR_STATIC_SERVERS": "game1.example:24500, game1.example:24501",
    })
    assert s.is_production
    assert s.static_servers == (("game1.example", 24500), ("game1.example", 24501))
    with pytest.raises(ConfigError) as exc:
        load_settings({
            "DEADAIR_ENV": "production",
            "DEADAIR_TICKET_SECRET": "weak-but-secret",
            "DEADAIR_SERVER_API_KEY": STRONG_B,
        })
    assert "weak-but-secret" not in str(exc.value)


def test_invalid_config_rejected():
    for env in (
        {"DEADAIR_ENV": "staging"},
        {"DEADAIR_ALLOCATOR": "kubernetes"},
        {"DEADAIR_ALLOCATOR": "static"},
        {"DEADAIR_PORT_MIN": "200", "DEADAIR_PORT_MAX": "100"},
        {"DEADAIR_PORT_MIN": "abc"},
        {"DEADAIR_ALLOCATOR": "static", "DEADAIR_STATIC_SERVERS": "nohostport"},
    ):
        with pytest.raises(ConfigError):
            load_settings(env)


def test_production_disables_api_docs(app_factory):
    client = app_factory(
        DEADAIR_ENV="production",
        DEADAIR_TICKET_SECRET=STRONG_A,
        DEADAIR_SERVER_API_KEY=STRONG_B,
        DEADAIR_ALLOCATOR="static",
        DEADAIR_STATIC_SERVERS="127.0.0.1:24500",
    )
    assert client.get("/docs").status_code == 404
    assert client.get("/openapi.json").status_code == 404
    assert client.get("/health").status_code == 200


# ------------------------------------------------------------------ identity
def test_sanitize_display_name():
    assert sanitize_display_name("  Night\t\n Owl ") == "Night Owl"
    assert sanitize_display_name("<script>x</script>") == "scriptxscript"
    assert sanitize_display_name("Zoë_99-a.b") == "Zoë_99-a.b"
    assert sanitize_display_name("ｆｕｌｌ") == "full"  # NFKC
    for bad in ("", "   ", "!!!", "x" * 21, "‮​"):
        with pytest.raises(ValueError):
            sanitize_display_name(bad)


def test_identity_providers():
    providers = build_providers()
    assert set(providers) == {"guest", "steam", "epic"}
    ident = GuestIdentityProvider().authenticate({"display_name": " Sam "})
    assert (ident.provider, ident.provider_uid, ident.display_name) == ("guest", None, "Sam")
    for stub in (SteamIdentityProvider(), EpicIdentityProvider()):
        with pytest.raises(NotImplementedError):
            stub.authenticate({"ticket": "x"})
