from typing import Annotated

import pytest
from fastapi import Depends
from fastapi.testclient import TestClient
from pydantic import SecretStr
from sqlalchemy.orm import Session

from app.core.config import Settings
from app.database.session import create_db_engine, get_db_session
from app.main import create_app

DATABASE_URL = "postgresql://user:fake%40password@db.example.test:5432/postgres"


def test_database_engine_uses_psycopg_and_tls():
    engine = create_db_engine(SecretStr(DATABASE_URL))
    try:
        assert engine.url.drivername == "postgresql+psycopg"
        assert engine.url.password == "fake@password"
        assert engine.url.query["sslmode"] == "require"
    finally:
        engine.dispose()


def test_database_engine_preserves_certificate_verification():
    url = SecretStr(f"{DATABASE_URL}?sslmode=verify-full&sslrootcert=root.crt")
    engine = create_db_engine(url)
    try:
        assert engine.url.query["sslmode"] == "verify-full"
        assert engine.url.query["sslrootcert"] == "root.crt"
    finally:
        engine.dispose()


@pytest.mark.parametrize(
    "url",
    [
        "fake-secret",
        "https://db.example.test",
        f"{DATABASE_URL}?sslmode=disable",
    ],
)
def test_database_engine_rejects_invalid_configuration(url: str):
    with pytest.raises(ValueError, match="RECALLAI_DATABASE_URL") as error:
        create_db_engine(SecretStr(url))

    assert url not in str(error.value)


@pytest.mark.parametrize(
    ("database_url", "expected_status"),
    [(None, 503), (SecretStr(DATABASE_URL), 200)],
)
def test_database_session_dependency(database_url: SecretStr | None, expected_status: int):
    app = create_app(Settings(database_url=database_url))

    @app.get("/session")
    def probe(session: Annotated[Session, Depends(get_db_session)]):
        return {"dialect": session.get_bind().dialect.name}

    with TestClient(app) as client:
        response = client.get("/session")

    assert response.status_code == expected_status
    if expected_status == 200:
        assert response.json() == {"dialect": "postgresql"}
