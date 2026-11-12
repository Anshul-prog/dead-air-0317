from __future__ import annotations

import sys
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from app.main import create_app  # noqa: E402
from app.settings import load_settings  # noqa: E402

TEST_SECRET = "unit-test-ticket-secret"
TEST_SERVER_KEY = "unit-test-server-key"
SERVER_HEADERS = {"X-Server-Key": TEST_SERVER_KEY}


def make_env(tmp_path, **overrides) -> dict:
    env = {
        "DEADAIR_ENV": "development",
        "DATABASE_URL": f"sqlite:///{(tmp_path / 'test.db').as_posix()}",
        "DEADAIR_TICKET_SECRET": TEST_SECRET,
        "DEADAIR_SERVER_API_KEY": TEST_SERVER_KEY,
        "DEADAIR_ALLOCATOR": "fake",
        "DEADAIR_REAPER_ENABLED": "0",
        "DEADAIR_RATE_GENERAL": "100000",
        "DEADAIR_RATE_STRICT": "100000",
        "DEADAIR_LOG_DIR": str(tmp_path / "logs"),
    }
    env.update({k: str(v) for k, v in overrides.items()})
    return env


@pytest.fixture
def app_factory(tmp_path):
    clients = []

    def _make(**overrides) -> TestClient:
        app = create_app(load_settings(make_env(tmp_path, **overrides)))
        client = TestClient(app)
        client.__enter__()
        clients.append(client)
        return client

    yield _make
    for client in clients:
        client.__exit__(None, None, None)


@pytest.fixture
def client(app_factory) -> TestClient:
    return app_factory()


@pytest.fixture
def ctx(client):
    return client.app.state.ctx


class Guest:
    def __init__(self, client: TestClient, name: str):
        r = client.post("/v1/auth/guest", json={"display_name": name})
        assert r.status_code == 200, r.text
        body = r.json()
        self.client = client
        self.name = name
        self.id = body["player_id"]
        self.token = body["token"]
        self.headers = {"Authorization": f"Bearer {self.token}"}

    def post(self, path: str, json=None):
        return self.client.post(path, json=json, headers=self.headers)

    def get(self, path: str):
        return self.client.get(path, headers=self.headers)


@pytest.fixture
def guest(client):
    counter = {"n": 0}

    def _make(name: str | None = None) -> Guest:
        counter["n"] += 1
        return Guest(client, name or f"Player {counter['n']}")

    return _make


def heartbeat(client, session_id, state="lobby", players=(), port=24500, headers=None):
    return client.post(
        f"/v1/servers/{session_id}/heartbeat",
        json={"state": state, "players": list(players), "port": port},
        headers=SERVER_HEADERS if headers is None else headers,
    )
