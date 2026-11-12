"""All configuration lives here. Everything is read from environment variables.

Development defaults are deliberately, obviously insecure. With
DEADAIR_ENV=production the backend refuses to start while a default (or too
short) secret is still in use.
"""
from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping, Optional

BACKEND_DIR = Path(__file__).resolve().parents[1]
DEFAULT_PROJECT_ROOT = BACKEND_DIR.parent

DEFAULT_TICKET_SECRET = "dev-insecure-ticket-secret-do-not-use-in-prod"
DEFAULT_SERVER_API_KEY = "dev-insecure-server-key-do-not-use-in-prod"
DEFAULT_SERVER_CMD = (
    '"{godot}" --headless --path "{project}" -- --server --port={port} '
    "--session={session_id} --backend={backend_url}"
)
MIN_PRODUCTION_SECRET_LEN = 32

MAX_PLAYERS = 4
PLAYER_TOKEN_TTL = 30 * 24 * 3600


class ConfigError(RuntimeError):
    """Raised when the configuration is invalid or unsafe."""


@dataclass(frozen=True)
class Settings:
    env: str
    database_url: str
    ticket_secret: str
    server_api_key: str
    public_host: str
    port_min: int
    port_max: int
    server_cmd: str
    godot_bin: str
    project_path: str
    backend_url: str
    allocator: str
    static_servers: tuple[tuple[str, int], ...]
    log_dir: str
    # timeouts (seconds)
    ticket_ttl: int
    heartbeat_timeout: int
    server_startup_timeout: int
    empty_lobby_timeout: int
    max_session_age: int
    reaper_interval: float
    reaper_enabled: bool
    ended_retention: int
    # rate limits (requests per minute)
    rate_general: int
    rate_strict: int
    trust_proxy: bool
    cors_origins: tuple[str, ...]

    @property
    def is_production(self) -> bool:
        return self.env == "production"


def _parse_env_file(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        key, value = key.strip(), value.strip()
        if len(value) >= 2:
            if value[0] == value[-1] == "'":
                value = value[1:-1]
            elif value[0] == value[-1] == '"' and '"' not in value[1:-1]:
                value = value[1:-1]
        out[key] = value
    return out


def _int(env: Mapping[str, str], key: str, default: int) -> int:
    raw = env.get(key)
    if raw is None or raw == "":
        return default
    try:
        return int(raw)
    except ValueError as exc:
        raise ConfigError(f"{key} must be an integer") from exc


def _bool(env: Mapping[str, str], key: str, default: bool) -> bool:
    raw = env.get(key)
    if raw is None or raw == "":
        return default
    return raw.strip().lower() in ("1", "true", "yes", "on")


def _parse_static_servers(raw: str) -> tuple[tuple[str, int], ...]:
    servers = []
    for item in raw.split(","):
        item = item.strip()
        if not item:
            continue
        host, sep, port = item.rpartition(":")
        if not sep or not host or not port.isdigit():
            raise ConfigError("DEADAIR_STATIC_SERVERS entries must look like host:port")
        servers.append((host, int(port)))
    return tuple(servers)


def load_settings(env: Optional[Mapping[str, str]] = None) -> Settings:
    """Build Settings. With env=None, read os.environ (plus backend/.env if present;
    real environment variables win over the file)."""
    if env is None:
        merged: dict[str, str] = {}
        env_file = Path(os.environ.get("DEADAIR_ENV_FILE", BACKEND_DIR / ".env"))
        if env_file.is_file():
            merged.update(_parse_env_file(env_file))
        merged.update(os.environ)
        env = merged

    def get(key: str, default: str) -> str:
        value = env.get(key)
        return default if value is None or value == "" else value

    deadair_env = get("DEADAIR_ENV", "development").strip().lower()
    if deadair_env not in ("development", "production"):
        raise ConfigError("DEADAIR_ENV must be 'development' or 'production'")

    database_url = get("DATABASE_URL", "sqlite:///./deadair.db")
    if database_url.startswith("postgres://"):
        database_url = "postgresql://" + database_url[len("postgres://"):]

    project_path = get("DEADAIR_PROJECT_PATH", str(DEFAULT_PROJECT_ROOT))
    godot_default = str(
        DEFAULT_PROJECT_ROOT / "tools" / "godot" / "Godot_v4.7.2-stable_win64_console.exe"
    )

    allocator = get("DEADAIR_ALLOCATOR", "local").strip().lower()
    if allocator not in ("local", "static", "fake"):
        raise ConfigError("DEADAIR_ALLOCATOR must be 'local', 'static' or 'fake'")

    port_min = _int(env, "DEADAIR_PORT_MIN", 24500)
    port_max = _int(env, "DEADAIR_PORT_MAX", 24599)
    if not (1 <= port_min <= port_max <= 65535):
        raise ConfigError("DEADAIR_PORT_MIN/DEADAIR_PORT_MAX must satisfy 1 <= min <= max <= 65535")

    static_servers = _parse_static_servers(get("DEADAIR_STATIC_SERVERS", ""))
    if allocator == "static" and not static_servers:
        raise ConfigError("DEADAIR_ALLOCATOR=static requires DEADAIR_STATIC_SERVERS=host:port,...")

    settings = Settings(
        env=deadair_env,
        database_url=database_url,
        ticket_secret=get("DEADAIR_TICKET_SECRET", DEFAULT_TICKET_SECRET),
        server_api_key=get("DEADAIR_SERVER_API_KEY", DEFAULT_SERVER_API_KEY),
        public_host=get("DEADAIR_PUBLIC_HOST", "127.0.0.1"),
        port_min=port_min,
        port_max=port_max,
        server_cmd=get("DEADAIR_SERVER_CMD", DEFAULT_SERVER_CMD),
        godot_bin=get("DEADAIR_GODOT_BIN", godot_default),
        project_path=project_path,
        backend_url=get("DEADAIR_BACKEND_URL", "http://127.0.0.1:8317"),
        allocator=allocator,
        static_servers=static_servers,
        log_dir=get("DEADAIR_LOG_DIR", str(BACKEND_DIR / "logs")),
        ticket_ttl=_int(env, "DEADAIR_TICKET_TTL", 60),
        heartbeat_timeout=_int(env, "DEADAIR_HEARTBEAT_TIMEOUT", 30),
        server_startup_timeout=_int(env, "DEADAIR_SERVER_STARTUP_TIMEOUT", 60),
        empty_lobby_timeout=_int(env, "DEADAIR_EMPTY_LOBBY_TIMEOUT", 300),
        max_session_age=_int(env, "DEADAIR_MAX_SESSION_AGE", 4 * 3600),
        reaper_interval=float(get("DEADAIR_REAPER_INTERVAL", "5")),
        reaper_enabled=_bool(env, "DEADAIR_REAPER_ENABLED", True),
        ended_retention=_int(env, "DEADAIR_ENDED_RETENTION", 24 * 3600),
        rate_general=_int(env, "DEADAIR_RATE_GENERAL", 30),
        rate_strict=_int(env, "DEADAIR_RATE_STRICT", 10),
        trust_proxy=_bool(env, "DEADAIR_TRUST_PROXY", False),
        cors_origins=tuple(
            o.strip() for o in get("DEADAIR_CORS_ORIGINS", "").split(",") if o.strip()
        ),
    )
    validate_for_environment(settings)
    return settings


def validate_for_environment(settings: Settings) -> None:
    """Refuse to run in production with default / weak secrets."""
    if not settings.is_production:
        return
    problems = []
    for name, value, default in (
        ("DEADAIR_TICKET_SECRET", settings.ticket_secret, DEFAULT_TICKET_SECRET),
        ("DEADAIR_SERVER_API_KEY", settings.server_api_key, DEFAULT_SERVER_API_KEY),
    ):
        if value == default:
            problems.append(f"{name} is still the insecure development default")
        elif len(value) < MIN_PRODUCTION_SECRET_LEN:
            problems.append(f"{name} must be at least {MIN_PRODUCTION_SECRET_LEN} characters")
    if settings.ticket_secret == settings.server_api_key:
        problems.append("DEADAIR_TICKET_SECRET and DEADAIR_SERVER_API_KEY must differ")
    if settings.allocator == "fake":
        problems.append("DEADAIR_ALLOCATOR=fake is for tests only")
    if problems:
        raise ConfigError(
            "Refusing to start with DEADAIR_ENV=production: " + "; ".join(problems)
        )
