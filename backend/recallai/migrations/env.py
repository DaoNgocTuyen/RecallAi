from alembic import context

from app.core.config import Settings
from app.database.session import create_db_engine
from app.features.accounts.models import User
from app.features.classrooms import models as classroom_models  # noqa: F401
from app.features.question_bank.models import BankQuestion  # noqa: F401

VERSION_TABLE = "recallai_alembic_version"


def include_name(name, type_, parent_names):
    return type_ != "schema" or name == "recallai"


def run_migrations_offline() -> None:
    context.configure(
        dialect_name="postgresql",
        literal_binds=True,
        version_table=VERSION_TABLE,
        version_table_schema="public",
    )
    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    database_url = Settings().database_url
    if database_url is None:
        raise RuntimeError("Set RECALLAI_DATABASE_URL before running migrations.")

    engine = create_db_engine(database_url)
    try:
        with engine.connect() as connection:
            context.configure(
                connection=connection,
                target_metadata=User.metadata,
                include_schemas=True,
                include_name=include_name,
                version_table=VERSION_TABLE,
                version_table_schema="public",
            )
            with context.begin_transaction():
                context.run_migrations()
    finally:
        engine.dispose()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
