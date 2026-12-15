"""Teacher-only student detail from immutable, graded assignment snapshots."""

from datetime import datetime
from decimal import ROUND_HALF_UP, Decimal
from typing import Annotated, Literal
from uuid import UUID

import sqlalchemy as sa
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict, StrictBool

from app.features.accounts.models import User
from app.features.accounts.router import Database
from app.features.classrooms import models as m
from app.features.classrooms.classes import owned_class
from app.features.classrooms.common import PrivateRoute, Teacher, fail, utc
from app.features.exam_import.provider import ImportFailure
from app.features.learning_guidance import OutcomeCounts
from app.features.learning_guidance.individual import Evidence, Topic, group_mistakes
from app.integrations.groq_flashcards import GroqLimit, groq_key
from app.integrations.groq_insights import apply_focus, safe_facts, select_focus

router = APIRouter(tags=["classroom-results"], route_class=PrivateRoute)
PATH = "/classrooms/{classroom_id}/members/{student_id}/learning-insights"


class Assessment(BaseModel):
    assignment_id: UUID
    attempt_id: UUID
    title: str
    kind: str
    submitted_at: datetime
    score_percent: float
    graded_count: int
    correct_count: int
    wrong_count: int
    unanswered_count: int


class Report(BaseModel):
    student_id: UUID
    submission_count: int
    average_score: float | None
    history: list[Assessment]
    correct_count: int
    graded_count: int
    unanswered_count: int
    wrong_count: int
    source: Literal["local", "groq"] = "local"
    ai_status: Literal[
        "not_requested", "no_evidence", "limited", "unavailable", "ready"
    ]
    items: list[Topic]


class Consent(BaseModel):
    model_config = ConfigDict(extra="forbid")
    use_ai: StrictBool


def plain(blocks, limit):
    text = " ".join(
        block.get("text", "")
        for block in blocks
        if block.get("type") in {"text", "math"}
    )
    text = " ".join(text.split())
    return text if len(text) <= limit else text[: limit - 1] + "…"


def mistake_rows(db, attempt_ids):
    stmt = (
        sa.select(m.Assignment.title, m.AssignmentItem, m.Answer.choice_id)
        .select_from(m.Attempt)
        .join(m.Assignment, m.Assignment.id == m.Attempt.assignment_id)
        .join(m.Answer, m.Answer.attempt_id == m.Attempt.id)
        .join(
            m.AssignmentItem,
            sa.and_(
                m.AssignmentItem.id == m.Answer.item_id,
                m.AssignmentItem.assignment_id == m.Assignment.id,
            ),
        )
        .where(
            m.Attempt.id.in_(attempt_ids),
            m.Answer.choice_id != m.AssignmentItem.correct_choice_id,
        )
        .order_by(
            m.Attempt.submitted_at.desc(), m.Attempt.id, m.AssignmentItem.position
        )
        .execution_options(yield_per=5)
    )
    for title, item, chosen in db.execute(stmt):
        correct = item.correct_choice_id
        choices = {
            option["id"]: plain(option["blocks"], 140)
            for option in item.content_json["choices"]
            if option["id"] in (chosen, correct)
        }
        yield (
            item.chapter_id,
            item.chapter_label_snapshot,
            Evidence(
                assignment_title=title,
                position=item.position,
                question=plain(item.content_json["blocks"], 280),
                selected_choice_id=chosen,
                correct_choice_id=correct,
                selected_text=choices[chosen],
                correct_text=choices[correct],
            ),
        )


def average_score(scores: list[Decimal]) -> float | None:
    """Every graded submission counts once; a missing submission is not a zero."""
    if not scores:
        return None
    return float(
        (sum(scores) / len(scores)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
    )


def graded_rows(db, classroom_id, student_id=None):
    stmt = (
        sa.select(
            m.Attempt.id,
            m.Attempt.student_id,
            m.Attempt.assignment_id,
            m.Assignment.title,
            m.Assignment.kind,
            m.Attempt.submitted_at,
            m.Result.score_percent,
            m.Result.graded_count,
            m.Result.correct_count,
            m.Result.wrong_count,
            m.Result.unanswered_count,
        )
        .join(m.Assignment, m.Assignment.id == m.Attempt.assignment_id)
        .join(m.Result, m.Result.attempt_id == m.Attempt.id)
        .join(
            m.Member,
            sa.and_(
                m.Member.classroom_id == m.Assignment.classroom_id,
                m.Member.student_id == m.Attempt.student_id,
            ),
        )
        .where(
            m.Assignment.classroom_id == classroom_id,
            m.Attempt.status == "submitted",
            m.Member.status == "active",
        )
        .order_by(m.Attempt.submitted_at.desc(), m.Attempt.id)
    )
    if student_id is not None:
        stmt = stmt.where(m.Attempt.student_id == student_id)
    return db.execute(stmt).all()


def assessment(row) -> Assessment:
    return Assessment(
        assignment_id=row.assignment_id,
        attempt_id=row.id,
        title=row.title,
        kind=row.kind,
        submitted_at=utc(row.submitted_at),
        score_percent=float(row.score_percent),
        graded_count=row.graded_count,
        correct_count=row.correct_count,
        wrong_count=row.wrong_count,
        unanswered_count=row.unanswered_count,
    )


def load_report(classroom_id: UUID, student_id: UUID, actor: Teacher, db: Database):
    owned_class(db, actor, classroom_id)
    student_name = db.scalar(
        sa.select(User.full_name)
        .join(m.Member, m.Member.student_id == User.id)
        .where(
            m.Member.classroom_id == classroom_id,
            m.Member.student_id == student_id,
            m.Member.status == "active",
        )
    )
    if student_name is None:
        fail(404, "member_not_found")
    # Freeze the set of submissions so a concurrent submit can't change the
    # denominator between loading totals and selecting examples. No drafts.
    graded = graded_rows(db, classroom_id, student_id)
    counts = OutcomeCounts(
        sum(r.correct_count for r in graded),
        sum(r.wrong_count for r in graded),
        sum(r.unanswered_count for r in graded),
    )
    rows = mistake_rows(db, [r.id for r in graded if r.wrong_count])
    report = Report(
        student_id=student_id,
        submission_count=len(graded),
        average_score=average_score([r.score_percent for r in graded]),
        history=[assessment(r) for r in graded],
        correct_count=counts.correct_count,
        graded_count=counts.opportunity_count,
        unanswered_count=counts.unanswered_count,
        wrong_count=counts.wrong_count,
        items=group_mistakes(rows, counts),
        ai_status="not_requested" if counts.wrong_count else "no_evidence",
    )
    teacher_id = actor.id
    db.rollback()  # Release the read-only session before any provider wait.
    return report, student_name, teacher_id


Detail = Annotated[tuple[Report, str, UUID], Depends(load_report)]


@router.get(PATH)
def member_insights(detail: Detail) -> Report:
    return detail[0]


@router.post(PATH)
async def analyze_member(request: Request, body: Consent, detail: Detail) -> Report:
    report, name, teacher_id = detail
    if not body.use_ai or not report.items:
        return report
    facts = safe_facts(report.items, name)
    if not facts:
        report.ai_status = "unavailable"
        return report
    gate = request.app.state.flashcard_gate
    try:
        key = groq_key(request.app.state.settings)
        with gate.slot(teacher_id):
            try:
                selection = await select_focus(facts, key)
                apply_focus(report.items, facts, selection)
            finally:
                gate.cooldown(teacher_id)
        report.source, report.ai_status = "groq", "ready"
    except GroqLimit as exc:
        gate.cooldown(teacher_id, exc.retry_after)
        report.ai_status = "limited"
    except HTTPException as exc:
        if exc.status_code != 429:
            raise
        report.ai_status = "limited"
    except ImportFailure:
        report.ai_status = "unavailable"
    return report
