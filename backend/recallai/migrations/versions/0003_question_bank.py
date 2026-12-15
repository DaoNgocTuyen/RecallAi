"""Private question bank, including imported math, tables and figures."""

import sqlalchemy as sa
from alembic import op

revision = "0003_question_bank"
down_revision = "0002_lock_user_workspace"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "bank_questions",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column(
            "owner_id",
            sa.Uuid(),
            sa.ForeignKey("recallai.users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("fingerprint", sa.String(64), nullable=False),
        sa.Column("source", sa.Text(), nullable=False),
        sa.Column("topic", sa.Text(), nullable=False),
        sa.Column("preview", sa.Text(), nullable=False),
        sa.Column("search_text", sa.Text(), nullable=False),
        sa.Column("has_answer", sa.Boolean(), nullable=False),
        sa.Column("content", sa.JSON(), nullable=False),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.UniqueConstraint("owner_id", "fingerprint", name="uq_bank_owner_content"),
        schema="recallai",
    )
    op.create_index(
        "ix_bank_owner_updated",
        "bank_questions",
        ["owner_id", "updated_at", "id"],
        schema="recallai",
    )


def downgrade():
    op.drop_table("bank_questions", schema="recallai")
