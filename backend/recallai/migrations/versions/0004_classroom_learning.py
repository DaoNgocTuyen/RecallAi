"""Private classrooms, exams, frozen assignments, attempt results and flashcards."""

import sqlalchemy as sa
from alembic import op

revision = "0004_classroom_learning"
down_revision = "0003_question_bank"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "classrooms",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("owner_id", sa.Uuid(), nullable=False),
        sa.Column("name", sa.String(length=160), nullable=False),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.CheckConstraint(
            "status IN ('active','archived')", name="ck_classroom_status"
        ),
        sa.ForeignKeyConstraint(
            ["owner_id"],
            ["recallai.users.id"],
        ),
        sa.PrimaryKeyConstraint("id"),
        schema="recallai",
    )
    op.create_index(
        "ix_classrooms_owner",
        "classrooms",
        ["owner_id"],
        unique=False,
        schema="recallai",
    )
    op.create_table(
        "exam_chapters",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("owner_id", sa.Uuid(), nullable=False),
        sa.Column("name", sa.String(length=160), nullable=False),
        sa.Column("normalized_name", sa.Text(), nullable=False),
        sa.ForeignKeyConstraint(
            ["owner_id"],
            ["recallai.users.id"],
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("owner_id", "normalized_name", name="uq_exam_chapter_name"),
        schema="recallai",
    )
    op.create_table(
        "flashcard_decks",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("owner_id", sa.Uuid(), nullable=False),
        sa.Column("name", sa.String(length=160), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["owner_id"], ["recallai.users.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        schema="recallai",
    )
    op.create_index(
        "ix_flashcard_decks_owner",
        "flashcard_decks",
        ["owner_id"],
        unique=False,
        schema="recallai",
    )
    op.create_table(
        "classroom_invitations",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("classroom_id", sa.Uuid(), nullable=False),
        sa.Column("email_normalized", sa.String(length=254), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("responded_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("accepted_by_user_id", sa.Uuid(), nullable=True),
        sa.CheckConstraint(
            "status IN ('pending','accepted','revoked','declined','expired')",
            name="ck_classroom_invite_status",
        ),
        sa.ForeignKeyConstraint(
            ["accepted_by_user_id"],
            ["recallai.users.id"],
        ),
        sa.ForeignKeyConstraint(
            ["classroom_id"], ["recallai.classrooms.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        schema="recallai",
    )
    op.create_index(
        "ix_classroom_invites_class_time",
        "classroom_invitations",
        ["classroom_id", "created_at"],
        unique=False,
        schema="recallai",
    )
    op.create_index(
        "ix_classroom_invites_email",
        "classroom_invitations",
        ["email_normalized", "status"],
        unique=False,
        schema="recallai",
    )
    op.create_index(
        "uq_classroom_pending_invite",
        "classroom_invitations",
        ["classroom_id", "email_normalized"],
        unique=True,
        schema="recallai",
        postgresql_where=sa.text("status = 'pending'"),
        sqlite_where=sa.text("status = 'pending'"),
    )
    op.create_table(
        "classroom_members",
        sa.Column("classroom_id", sa.Uuid(), nullable=False),
        sa.Column("student_id", sa.Uuid(), nullable=False),
        sa.Column(
            "joined_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.CheckConstraint(
            "status IN ('active','removed')", name="ck_classroom_member_status"
        ),
        sa.ForeignKeyConstraint(
            ["classroom_id"], ["recallai.classrooms.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["student_id"],
            ["recallai.users.id"],
        ),
        sa.PrimaryKeyConstraint("classroom_id", "student_id"),
        schema="recallai",
    )
    op.create_index(
        "ix_classroom_members_student",
        "classroom_members",
        ["student_id", "status"],
        unique=False,
        schema="recallai",
    )
    op.create_table(
        "exams",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("owner_id", sa.Uuid(), nullable=False),
        sa.Column("title", sa.String(length=200), nullable=False),
        sa.Column("chapter_id", sa.Uuid(), nullable=False),
        sa.Column("revision", sa.Integer(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("archived_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("revision >= 1", name="ck_exam_revision"),
        sa.ForeignKeyConstraint(
            ["chapter_id"],
            ["recallai.exam_chapters.id"],
        ),
        sa.ForeignKeyConstraint(
            ["owner_id"],
            ["recallai.users.id"],
        ),
        sa.PrimaryKeyConstraint("id"),
        schema="recallai",
    )
    op.create_index(
        "ix_exams_owner_updated",
        "exams",
        ["owner_id", "updated_at"],
        unique=False,
        schema="recallai",
    )
    op.create_table(
        "flashcards",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("deck_id", sa.Uuid(), nullable=False),
        sa.Column("front", sa.Text(), nullable=False),
        sa.Column("back", sa.Text(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["deck_id"], ["recallai.flashcard_decks.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        schema="recallai",
    )
    op.create_index(
        "ix_flashcards_deck", "flashcards", ["deck_id"], unique=False, schema="recallai"
    )
    op.create_table(
        "assignments",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("classroom_id", sa.Uuid(), nullable=False),
        sa.Column("exam_id", sa.Uuid(), nullable=False),
        sa.Column("title", sa.String(length=200), nullable=False),
        sa.Column("chapter_label_snapshot", sa.String(length=160), nullable=False),
        sa.Column("kind", sa.String(length=16), nullable=False),
        sa.Column("opens_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("due_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("closed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("answer_visibility", sa.String(length=32), nullable=False),
        sa.Column("attempt_limit", sa.Integer(), nullable=False),
        sa.Column("publish_key", sa.Uuid(), nullable=False),
        sa.Column("publish_request_hash", sa.String(length=64), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("results_published_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "answer_visibility IN ('never','after_close_and_publish')",
            name="ck_assignment_answer_visibility",
        ),
        sa.CheckConstraint("kind IN ('homework','quiz')", name="ck_assignment_kind"),
        sa.CheckConstraint("attempt_limit = 1", name="ck_assignment_attempt_limit"),
        sa.CheckConstraint("due_at > opens_at", name="ck_assignment_window"),
        sa.ForeignKeyConstraint(
            ["classroom_id"],
            ["recallai.classrooms.id"],
        ),
        sa.ForeignKeyConstraint(
            ["exam_id"],
            ["recallai.exams.id"],
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "classroom_id", "publish_key", name="uq_assignment_publish_key"
        ),
        schema="recallai",
    )
    op.create_index(
        "ix_assignments_class_time",
        "assignments",
        ["classroom_id", "created_at"],
        unique=False,
        schema="recallai",
    )
    op.create_table(
        "exam_items",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("exam_id", sa.Uuid(), nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("chapter_id", sa.Uuid(), nullable=False),
        sa.Column("source_name", sa.String(length=250), nullable=True),
        sa.Column("page", sa.Integer(), nullable=True),
        sa.Column("question_json", sa.JSON(), nullable=False),
        sa.CheckConstraint("position >= 1", name="ck_exam_item_position"),
        sa.ForeignKeyConstraint(
            ["chapter_id"],
            ["recallai.exam_chapters.id"],
        ),
        sa.ForeignKeyConstraint(["exam_id"], ["recallai.exams.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("exam_id", "position", name="uq_exam_item_position"),
        schema="recallai",
    )
    op.create_table(
        "assignment_items",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("assignment_id", sa.Uuid(), nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("chapter_id", sa.Uuid(), nullable=False),
        sa.Column("chapter_label_snapshot", sa.String(length=160), nullable=False),
        sa.Column("content_json", sa.JSON(), nullable=False),
        sa.Column("correct_choice_id", sa.String(length=1), nullable=False),
        sa.CheckConstraint(
            "correct_choice_id IN ('A','B','C','D','E','F')",
            name="ck_assignment_answer",
        ),
        sa.CheckConstraint("position >= 1", name="ck_assignment_item_position"),
        sa.ForeignKeyConstraint(
            ["assignment_id"], ["recallai.assignments.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["chapter_id"],
            ["recallai.exam_chapters.id"],
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "assignment_id", "position", name="uq_assignment_item_position"
        ),
        schema="recallai",
    )
    op.create_table(
        "assignment_recipients",
        sa.Column("assignment_id", sa.Uuid(), nullable=False),
        sa.Column("student_id", sa.Uuid(), nullable=False),
        sa.ForeignKeyConstraint(
            ["assignment_id"], ["recallai.assignments.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["student_id"],
            ["recallai.users.id"],
        ),
        sa.PrimaryKeyConstraint("assignment_id", "student_id"),
        schema="recallai",
    )
    op.create_index(
        "ix_assignment_recipients_student",
        "assignment_recipients",
        ["student_id"],
        unique=False,
        schema="recallai",
    )
    op.create_table(
        "attempts",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("assignment_id", sa.Uuid(), nullable=False),
        sa.Column("student_id", sa.Uuid(), nullable=False),
        sa.Column("attempt_no", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column(
            "started_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("submitted_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("revision", sa.Integer(), nullable=False),
        sa.Column("finalized_answers_hash", sa.String(length=64), nullable=True),
        sa.CheckConstraint(
            "status IN ('in_progress','submitted')", name="ck_attempt_status"
        ),
        sa.CheckConstraint(
            "attempt_no = 1 AND revision >= 0", name="ck_attempt_number_revision"
        ),
        sa.ForeignKeyConstraint(
            ["assignment_id", "student_id"],
            [
                "recallai.assignment_recipients.assignment_id",
                "recallai.assignment_recipients.student_id",
            ],
            name="fk_attempt_recipient",
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "assignment_id", "student_id", "attempt_no", name="uq_attempt_student"
        ),
        schema="recallai",
    )
    op.create_table(
        "attempt_answers",
        sa.Column("attempt_id", sa.Uuid(), nullable=False),
        sa.Column("item_id", sa.Uuid(), nullable=False),
        sa.Column("choice_id", sa.String(length=1), nullable=False),
        sa.CheckConstraint(
            "choice_id IN ('A','B','C','D','E','F')", name="ck_attempt_answer_choice"
        ),
        sa.ForeignKeyConstraint(
            ["attempt_id"], ["recallai.attempts.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["item_id"], ["recallai.assignment_items.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("attempt_id", "item_id"),
        schema="recallai",
    )
    op.create_table(
        "attempt_results",
        sa.Column("attempt_id", sa.Uuid(), nullable=False),
        sa.Column("correct_count", sa.Integer(), nullable=False),
        sa.Column("graded_count", sa.Integer(), nullable=False),
        sa.Column("wrong_count", sa.Integer(), nullable=False),
        sa.Column("unanswered_count", sa.Integer(), nullable=False),
        sa.Column("score_percent", sa.Numeric(precision=5, scale=2), nullable=False),
        sa.Column("feedback_text_draft", sa.Text(), nullable=False),
        sa.Column("feedback_text_published", sa.Text(), nullable=True),
        sa.Column(
            "graded_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("published_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "graded_count > 0 AND correct_count >= 0 AND wrong_count >= 0 AND unanswered_count >= 0 AND graded_count = correct_count + wrong_count + unanswered_count AND score_percent BETWEEN 0 AND 100",
            name="ck_attempt_result_counts",
        ),
        sa.ForeignKeyConstraint(
            ["attempt_id"], ["recallai.attempts.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("attempt_id"),
        schema="recallai",
    )

    # Backend connections own these tables. No client-side Supabase access is needed.
    if op.get_context().dialect.name == "postgresql":
        for name in (
            "classrooms",
            "exam_chapters",
            "flashcard_decks",
            "classroom_invitations",
            "classroom_members",
            "exams",
            "flashcards",
            "assignments",
            "exam_items",
            "assignment_items",
            "assignment_recipients",
            "attempts",
            "attempt_answers",
            "attempt_results",
        ):
            op.execute(f"ALTER TABLE recallai.{name} ENABLE ROW LEVEL SECURITY")
            op.execute(
                f"REVOKE ALL ON TABLE recallai.{name} FROM PUBLIC, anon, "
                "authenticated, authenticator, service_role"
            )


def downgrade():
    op.drop_table("attempt_results", schema="recallai")
    op.drop_table("attempt_answers", schema="recallai")
    op.drop_table("attempts", schema="recallai")
    op.drop_table("assignment_recipients", schema="recallai")
    op.drop_table("assignment_items", schema="recallai")
    op.drop_table("exam_items", schema="recallai")
    op.drop_table("assignments", schema="recallai")
    op.drop_table("flashcards", schema="recallai")
    op.drop_table("exams", schema="recallai")
    op.drop_table("classroom_members", schema="recallai")
    op.drop_table("classroom_invitations", schema="recallai")
    op.drop_table("flashcard_decks", schema="recallai")
    op.drop_table("exam_chapters", schema="recallai")
    op.drop_table("classrooms", schema="recallai")
