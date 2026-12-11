from collections.abc import Iterator

from fastapi import HTTPException, Request
from pydantic import SecretStr
from sqlalchemy import create_engine
from sqlalchemy.engine import Engine, make_url
from sqlalchemy.exc import ArgumentError
from sqlalchemy.orm import Session, sessionmaker


def create_db_engine(database_url: SecretStr) -> Engine:
    try:
        url = make_url(database_url.get_secret_value())
    except (ArgumentError, ValueError):
        raise ValueError("RECALLAI_DATABASE_URL must be a valid PostgreSQL URL.") from None

    if url.drivername not in {"postgresql", "postgres", "postgresql+psycopg"} or not (
        url.host and url.database
    ):
        raise ValueError("RECALLAI_DATABASE_URL must be a valid PostgreSQL URL.")

    sslmode = url.query.get("sslmode", "require")
    if sslmode not in {"require", "verify-ca", "verify-full"}:
        raise ValueError("RECALLAI_DATABASE_URL must require TLS.")

    url = url.set(drivername="postgresql+psycopg").update_query_dict({"sslmode": sslmode})
    return create_engine(
        url,
        connect_args={"connect_timeout": 5},
        pool_pre_ping=True,
        pool_size=5,
        max_overflow=0,
    )


def get_db_session(request: Request) -> Iterator[Session]:
    factory: sessionmaker[Session] | None = getattr(
        request.app.state, "db_session_factory", None
    )
    if factory is None:
        raise HTTPException(status_code=503, detail="Database is not configured.")

    with factory() as session:
        yield session
