"""Create the RecallAI user profiles table."""

import sqlalchemy as sa
from alembic import op

revision = "0001_create_users"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("ALTER TABLE public.recallai_alembic_version ENABLE ROW LEVEL SECURITY")
    op.execute(
        "REVOKE ALL ON public.recallai_alembic_version "
        "FROM PUBLIC, anon, authenticated, service_role"
    )
    op.execute(sa.schema.CreateSchema("recallai"))
    op.create_table(
        "users",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("full_name", sa.Text(), nullable=False),
        sa.Column(
            "preferred_workspace", sa.Text(), nullable=False, server_default="student"
        ),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint("full_name ~ '[^[:space:]]'", name="ck_users_full_name"),
        sa.CheckConstraint(
            "preferred_workspace IN ('student', 'teacher')",
            name="ck_users_preferred_workspace",
        ),
        sa.ForeignKeyConstraint(
            ["id"], ["auth.users.id"], name="fk_users_auth_user", ondelete="CASCADE"
        ),
        schema="recallai",
    )


def downgrade() -> None:
    op.drop_table("users", schema="recallai")
    op.execute(sa.schema.DropSchema("recallai"))
