from datetime import datetime
from uuid import UUID

import sqlalchemy as sa
from sqlalchemy.orm import Mapped, mapped_column

from app.database.base import Base

# Declare the FK target without including the Supabase-managed table in our metadata.
auth_users = sa.Table(
    "users",
    sa.MetaData(),
    sa.Column("id", sa.Uuid, primary_key=True),
    schema="auth",
)


class User(Base):
    __tablename__ = "users"
    __table_args__ = (
        sa.CheckConstraint("full_name ~ '[^[:space:]]'", name="ck_users_full_name"),
        sa.CheckConstraint(
            "preferred_workspace IN ('student', 'teacher')",
            name="ck_users_preferred_workspace",
        ),
        {"schema": "recallai"},
    )

    id: Mapped[UUID] = mapped_column(
        sa.Uuid,
        sa.ForeignKey(auth_users.c.id, name="fk_users_auth_user", ondelete="CASCADE"),
        primary_key=True,
    )
    full_name: Mapped[str] = mapped_column(sa.Text)
    preferred_workspace: Mapped[str] = mapped_column(
        sa.Text, server_default=sa.text("'student'")
    )
    workspace_selected_at: Mapped[datetime | None] = mapped_column(sa.DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(
        sa.DateTime(timezone=True), server_default=sa.func.now()
    )
    updated_at: Mapped[datetime] = mapped_column(
        sa.DateTime(timezone=True),
        server_default=sa.func.now(),
        onupdate=sa.func.now(),
    )
