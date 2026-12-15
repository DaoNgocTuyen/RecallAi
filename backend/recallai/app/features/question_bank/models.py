from datetime import datetime
from uuid import UUID, uuid4

import sqlalchemy as sa
from sqlalchemy.orm import Mapped, mapped_column

from app.database.base import Base


class BankQuestion(Base):
    __tablename__ = "bank_questions"
    __table_args__ = (
        sa.UniqueConstraint("owner_id", "fingerprint", name="uq_bank_owner_content"),
        sa.Index("ix_bank_owner_updated", "owner_id", "updated_at", "id"),
        {"schema": "recallai"},
    )

    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    owner_id: Mapped[UUID] = mapped_column(
        sa.ForeignKey("recallai.users.id", ondelete="CASCADE")
    )
    fingerprint: Mapped[str] = mapped_column(sa.String(64))
    source: Mapped[str] = mapped_column(sa.Text)
    topic: Mapped[str] = mapped_column(sa.Text)
    preview: Mapped[str] = mapped_column(sa.Text)
    search_text: Mapped[str] = mapped_column(sa.Text)
    has_answer: Mapped[bool]
    content: Mapped[dict] = mapped_column(sa.JSON)
    updated_at: Mapped[datetime] = mapped_column(
        sa.DateTime(timezone=True), server_default=sa.func.now(), onupdate=sa.func.now()
    )
