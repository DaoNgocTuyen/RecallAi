"""Record when the account commits to its workspace."""

import sqlalchemy as sa
from alembic import op

revision = "0002_lock_user_workspace"
down_revision = "0001_create_users"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column("workspace_selected_at", sa.DateTime(timezone=True), nullable=True),
        schema="recallai",
    )


def downgrade() -> None:
    op.drop_column("users", "workspace_selected_at", schema="recallai")
