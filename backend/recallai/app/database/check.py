import sys

from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app.core.config import Settings
from app.database.session import create_db_engine


def main() -> int:
    database_url = Settings().database_url
    if not database_url:
        print("Set RECALLAI_DATABASE_URL before checking the database.", file=sys.stderr)
        return 1

    try:
        engine = create_db_engine(database_url)
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1

    try:
        with engine.connect() as connection:
            connection.execute(text("SELECT 1"))
    except SQLAlchemyError:
        print("Database check failed. Check the host, credentials, and TLS settings.", file=sys.stderr)
        return 1
    finally:
        engine.dispose()

    print("Database connection OK.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
