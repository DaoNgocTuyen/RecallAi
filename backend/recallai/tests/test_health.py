import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app

HEALTH_PATH = "/api/v1/health"
FRONTEND_ORIGIN = "http://localhost:3000"


def test_health_returns_ok():
    with TestClient(create_app(Settings(cors_origins=[]))) as client:
        response = client.get(HEALTH_PATH)

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


@pytest.mark.parametrize(
    ("allowed_origins", "expected_origin"),
    [
        ([], None),
        (["http://localhost:4000"], None),
        ([FRONTEND_ORIGIN], FRONTEND_ORIGIN),
    ],
)
def test_health_cors(allowed_origins: list[str], expected_origin: str | None):
    with TestClient(create_app(Settings(cors_origins=allowed_origins))) as client:
        response = client.get(HEALTH_PATH, headers={"Origin": FRONTEND_ORIGIN})

    assert response.status_code == 200
    assert response.headers.get("access-control-allow-origin") == expected_origin
