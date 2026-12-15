from datetime import datetime
from decimal import Decimal
from uuid import UUID, uuid4

import sqlalchemy as sa
from sqlalchemy.orm import Mapped, mapped_column

from app.database.base import Base

SCHEMA = "recallai"


def fk(table, **kwargs):
    return sa.ForeignKey(f"{SCHEMA}.{table}.id", **kwargs)


def pk():
    return mapped_column(primary_key=True, default=uuid4)


def utc_column(**kwargs):
    return mapped_column(sa.DateTime(timezone=True), **kwargs)


def created():
    return utc_column(server_default=sa.func.now())


class Classroom(Base):
    __tablename__ = "classrooms"
    __table_args__ = (
        sa.CheckConstraint(
            "status IN ('active','archived')", name="ck_classroom_status"
        ),
        sa.Index("ix_classrooms_owner", "owner_id"),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    owner_id: Mapped[UUID] = mapped_column(fk("users"))
    name: Mapped[str] = mapped_column(sa.String(160))
    description: Mapped[str] = mapped_column(sa.Text)
    status: Mapped[str] = mapped_column(sa.String(16), default="active")
    created_at: Mapped[datetime] = created()


class Invitation(Base):
    __tablename__ = "classroom_invitations"
    __table_args__ = (
        sa.CheckConstraint(
            "status IN ('pending','accepted','revoked','declined','expired')",
            name="ck_classroom_invite_status",
        ),
        sa.Index(
            "uq_classroom_pending_invite",
            "classroom_id",
            "email_normalized",
            unique=True,
            postgresql_where=sa.text("status = 'pending'"),
            sqlite_where=sa.text("status = 'pending'"),
        ),
        sa.Index("ix_classroom_invites_email", "email_normalized", "status"),
        sa.Index("ix_classroom_invites_class_time", "classroom_id", "created_at"),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    classroom_id: Mapped[UUID] = mapped_column(fk("classrooms", ondelete="CASCADE"))
    email_normalized: Mapped[str] = mapped_column(sa.String(254))
    status: Mapped[str] = mapped_column(sa.String(16), default="pending")
    created_at: Mapped[datetime] = created()
    expires_at: Mapped[datetime] = utc_column()
    responded_at: Mapped[datetime | None] = utc_column()
    accepted_by_user_id: Mapped[UUID | None] = mapped_column(fk("users"))


class Member(Base):
    __tablename__ = "classroom_members"
    __table_args__ = (
        sa.CheckConstraint(
            "status IN ('active','removed')", name="ck_classroom_member_status"
        ),
        sa.Index("ix_classroom_members_student", "student_id", "status"),
        {"schema": SCHEMA},
    )

    classroom_id: Mapped[UUID] = mapped_column(
        fk("classrooms", ondelete="CASCADE"), primary_key=True
    )
    student_id: Mapped[UUID] = mapped_column(fk("users"), primary_key=True)
    joined_at: Mapped[datetime] = created()
    status: Mapped[str] = mapped_column(sa.String(16), default="active")


class Chapter(Base):
    __tablename__ = "exam_chapters"
    __table_args__ = (
        sa.UniqueConstraint("owner_id", "normalized_name", name="uq_exam_chapter_name"),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    owner_id: Mapped[UUID] = mapped_column(fk("users"))
    name: Mapped[str] = mapped_column(sa.String(160))
    normalized_name: Mapped[str] = mapped_column(sa.Text)


class Exam(Base):
    __tablename__ = "exams"
    __table_args__ = (
        sa.CheckConstraint("revision >= 1", name="ck_exam_revision"),
        sa.Index("ix_exams_owner_updated", "owner_id", "updated_at"),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    owner_id: Mapped[UUID] = mapped_column(fk("users"))
    title: Mapped[str] = mapped_column(sa.String(200))
    chapter_id: Mapped[UUID] = mapped_column(fk("exam_chapters"))
    revision: Mapped[int] = mapped_column(default=1)
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = utc_column(
        server_default=sa.func.now(), onupdate=sa.func.now()
    )
    archived_at: Mapped[datetime | None] = utc_column()


class ExamItem(Base):
    __tablename__ = "exam_items"
    __table_args__ = (
        sa.UniqueConstraint("exam_id", "position", name="uq_exam_item_position"),
        sa.CheckConstraint("position >= 1", name="ck_exam_item_position"),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    exam_id: Mapped[UUID] = mapped_column(fk("exams", ondelete="CASCADE"))
    position: Mapped[int]
    chapter_id: Mapped[UUID] = mapped_column(fk("exam_chapters"))
    source_name: Mapped[str | None] = mapped_column(sa.String(250))
    page: Mapped[int | None]
    question_json: Mapped[dict] = mapped_column(sa.JSON)


class Assignment(Base):
    __tablename__ = "assignments"
    __table_args__ = (
        sa.UniqueConstraint(
            "classroom_id", "publish_key", name="uq_assignment_publish_key"
        ),
        sa.CheckConstraint("due_at > opens_at", name="ck_assignment_window"),
        sa.CheckConstraint("kind IN ('homework','quiz')", name="ck_assignment_kind"),
        sa.CheckConstraint("attempt_limit = 1", name="ck_assignment_attempt_limit"),
        sa.CheckConstraint(
            "answer_visibility IN ('never','after_close_and_publish')",
            name="ck_assignment_answer_visibility",
        ),
        sa.Index("ix_assignments_class_time", "classroom_id", "created_at"),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    classroom_id: Mapped[UUID] = mapped_column(fk("classrooms"))
    exam_id: Mapped[UUID] = mapped_column(fk("exams"))
    title: Mapped[str] = mapped_column(sa.String(200))
    chapter_label_snapshot: Mapped[str] = mapped_column(sa.String(160))
    kind: Mapped[str] = mapped_column(sa.String(16))
    opens_at: Mapped[datetime] = utc_column()
    due_at: Mapped[datetime] = utc_column()
    closed_at: Mapped[datetime | None] = utc_column()
    answer_visibility: Mapped[str] = mapped_column(sa.String(32))
    attempt_limit: Mapped[int]
    publish_key: Mapped[UUID]
    publish_request_hash: Mapped[str] = mapped_column(sa.String(64))
    created_at: Mapped[datetime] = created()
    results_published_at: Mapped[datetime | None] = utc_column()


class AssignmentItem(Base):
    __tablename__ = "assignment_items"
    __table_args__ = (
        sa.UniqueConstraint(
            "assignment_id", "position", name="uq_assignment_item_position"
        ),
        sa.CheckConstraint("position >= 1", name="ck_assignment_item_position"),
        sa.CheckConstraint(
            "correct_choice_id IN ('A','B','C','D','E','F')",
            name="ck_assignment_answer",
        ),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    assignment_id: Mapped[UUID] = mapped_column(fk("assignments", ondelete="CASCADE"))
    position: Mapped[int]
    chapter_id: Mapped[UUID] = mapped_column(fk("exam_chapters"))
    chapter_label_snapshot: Mapped[str] = mapped_column(sa.String(160))
    content_json: Mapped[dict] = mapped_column(sa.JSON)
    correct_choice_id: Mapped[str] = mapped_column(sa.String(1))


class Recipient(Base):
    __tablename__ = "assignment_recipients"
    __table_args__ = (
        sa.Index("ix_assignment_recipients_student", "student_id"),
        {"schema": SCHEMA},
    )

    assignment_id: Mapped[UUID] = mapped_column(
        fk("assignments", ondelete="CASCADE"), primary_key=True
    )
    student_id: Mapped[UUID] = mapped_column(fk("users"), primary_key=True)


class Attempt(Base):
    __tablename__ = "attempts"
    __table_args__ = (
        sa.UniqueConstraint(
            "assignment_id", "student_id", "attempt_no", name="uq_attempt_student"
        ),
        sa.ForeignKeyConstraint(
            ["assignment_id", "student_id"],
            [
                "recallai.assignment_recipients.assignment_id",
                "recallai.assignment_recipients.student_id",
            ],
            ondelete="CASCADE",
            name="fk_attempt_recipient",
        ),
        sa.CheckConstraint(
            "status IN ('in_progress','submitted')", name="ck_attempt_status"
        ),
        sa.CheckConstraint(
            "attempt_no = 1 AND revision >= 0", name="ck_attempt_number_revision"
        ),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    assignment_id: Mapped[UUID]
    student_id: Mapped[UUID]
    attempt_no: Mapped[int] = mapped_column(default=1)
    status: Mapped[str] = mapped_column(sa.String(16), default="in_progress")
    started_at: Mapped[datetime] = created()
    submitted_at: Mapped[datetime | None] = utc_column()
    revision: Mapped[int] = mapped_column(default=0)
    finalized_answers_hash: Mapped[str | None] = mapped_column(sa.String(64))


class Answer(Base):
    __tablename__ = "attempt_answers"
    __table_args__ = (
        sa.CheckConstraint(
            "choice_id IN ('A','B','C','D','E','F')", name="ck_attempt_answer_choice"
        ),
        {"schema": SCHEMA},
    )

    attempt_id: Mapped[UUID] = mapped_column(
        fk("attempts", ondelete="CASCADE"), primary_key=True
    )
    item_id: Mapped[UUID] = mapped_column(
        fk("assignment_items", ondelete="CASCADE"), primary_key=True
    )
    choice_id: Mapped[str] = mapped_column(sa.String(1))


class Result(Base):
    __tablename__ = "attempt_results"
    __table_args__ = (
        sa.CheckConstraint(
            "graded_count > 0 AND correct_count >= 0 AND wrong_count >= 0 AND unanswered_count >= 0 "
            "AND graded_count = correct_count + wrong_count + unanswered_count "
            "AND score_percent BETWEEN 0 AND 100",
            name="ck_attempt_result_counts",
        ),
        {"schema": SCHEMA},
    )

    attempt_id: Mapped[UUID] = mapped_column(
        fk("attempts", ondelete="CASCADE"), primary_key=True
    )
    correct_count: Mapped[int]
    graded_count: Mapped[int]
    wrong_count: Mapped[int]
    unanswered_count: Mapped[int]
    score_percent: Mapped[Decimal] = mapped_column(sa.Numeric(5, 2))
    feedback_text_draft: Mapped[str] = mapped_column(sa.Text, default="")
    feedback_text_published: Mapped[str | None] = mapped_column(sa.Text)
    graded_at: Mapped[datetime] = created()
    published_at: Mapped[datetime | None] = utc_column()


class Deck(Base):
    __tablename__ = "flashcard_decks"
    __table_args__ = (
        sa.Index("ix_flashcard_decks_owner", "owner_id"),
        {"schema": SCHEMA},
    )

    id: Mapped[UUID] = pk()
    owner_id: Mapped[UUID] = mapped_column(fk("users", ondelete="CASCADE"))
    name: Mapped[str] = mapped_column(sa.String(160))
    created_at: Mapped[datetime] = created()


class Card(Base):
    __tablename__ = "flashcards"
    __table_args__ = (sa.Index("ix_flashcards_deck", "deck_id"), {"schema": SCHEMA})

    id: Mapped[UUID] = pk()
    deck_id: Mapped[UUID] = mapped_column(fk("flashcard_decks", ondelete="CASCADE"))
    front: Mapped[str] = mapped_column(sa.Text)
    back: Mapped[str] = mapped_column(sa.Text)
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = utc_column(
        server_default=sa.func.now(), onupdate=sa.func.now()
    )
