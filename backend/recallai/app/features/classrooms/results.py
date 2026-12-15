from collections import Counter, defaultdict
from uuid import UUID

import sqlalchemy as sa
from fastapi import APIRouter

from app.features.accounts.models import User
from app.features.accounts.router import Database
from app.features.classrooms import models as m
from app.features.classrooms.assignments import (
    answer_map,
    answer_rows,
    assignment_scope,
    closed,
    question_dto,
    receipt,
    snapshot_items,
    student_attempt,
)
from app.features.classrooms.common import (
    Page,
    PrivateRoute,
    Student,
    Teacher,
    fail,
    now,
    page_rows,
    paged,
    utc,
)
from app.features.classrooms.schemas import FeedbackWrite
from app.features.learning_guidance import (
    AggregateEvidence,
    ChapterEvidence,
    ItemEvidence,
    OutcomeCounts,
    build_guidance,
)

router = APIRouter(tags=["classroom-results"], route_class=PrivateRoute)


def summary(result):
    if result is None:
        return None
    return {
        "correct_count": result.correct_count,
        "graded_count": result.graded_count,
        "wrong_count": result.wrong_count,
        "unanswered_count": result.unanswered_count,
        "score_percent": float(result.score_percent),
    }


@router.get("/assignments/{assignment_id}/submissions")
def submissions(assignment_id: UUID, actor: Teacher, db: Database, page: Page):
    a = assignment_scope(db, actor, assignment_id)
    stmt = (
        sa.select(m.Recipient, User.full_name, m.Attempt, m.Result)
        .join(User, User.id == m.Recipient.student_id)
        .outerjoin(
            m.Attempt,
            sa.and_(
                m.Attempt.assignment_id == m.Recipient.assignment_id,
                m.Attempt.student_id == m.Recipient.student_id,
            ),
        )
        .outerjoin(m.Result, m.Result.attempt_id == m.Attempt.id)
        .where(m.Recipient.assignment_id == a.id)
        .order_by(User.full_name, m.Recipient.student_id)
    )
    rows, total = page_rows(db, stmt, page)
    at = now()
    items = []
    for member, name, attempt, result in rows:
        if attempt is not None and attempt.status == "submitted":
            state = "submitted"
        elif closed(a, at):
            state = "expired"
        else:
            state = "in_progress" if attempt else "not_started"
        items.append(
            {
                "student_id": member.student_id,
                "full_name": name,
                "state": state,
                "attempt_id": attempt.id if attempt else None,
                "submitted_at": utc(attempt.submitted_at) if attempt else None,
                "summary": summary(result) if state == "submitted" else None,
            }
        )
    return paged(items, total)


def submitted_result(db, assignment_id, attempt_id):
    row = db.execute(
        sa.select(m.Attempt, m.Result)
        .join(m.Result, m.Result.attempt_id == m.Attempt.id)
        .where(
            m.Attempt.id == attempt_id,
            m.Attempt.assignment_id == assignment_id,
            m.Attempt.status == "submitted",
        )
    ).one_or_none()
    if row is None:
        fail(404, "submission_not_found")
    return row


@router.get("/assignments/{assignment_id}/submissions/{attempt_id}")
def submission_detail(
    assignment_id: UUID, attempt_id: UUID, actor: Teacher, db: Database
):
    assignment_scope(db, actor, assignment_id)
    attempt, result = submitted_result(db, assignment_id, attempt_id)
    items = snapshot_items(db, assignment_id)
    return {
        **receipt(attempt),
        "items": [
            {**question_dto(i), "correct_choice_id": i.correct_choice_id} for i in items
        ],
        "answers": answer_rows(answer_map(db, attempt_id)),
        "summary": summary(result),
        "feedback_text_draft": result.feedback_text_draft,
        "published_at": utc(result.published_at),
    }


@router.put("/assignments/{assignment_id}/submissions/{attempt_id}/feedback")
def write_feedback(
    assignment_id: UUID,
    attempt_id: UUID,
    body: FeedbackWrite,
    actor: Teacher,
    db: Database,
):
    a = assignment_scope(db, actor, assignment_id, lock=True)
    _, result = submitted_result(db, assignment_id, attempt_id)
    if a.results_published_at is not None:
        fail(409, "results_already_published")
    result.feedback_text_draft = body.feedback_text
    response = {
        "attempt_id": attempt_id,
        "feedback_text_draft": result.feedback_text_draft,
    }
    db.commit()
    return response


@router.post("/assignments/{assignment_id}/publish-results")
def publish_results(assignment_id: UUID, actor: Teacher, db: Database):
    a = assignment_scope(db, actor, assignment_id, lock=True)
    at = now()
    if not closed(a, at):
        fail(409, "assignment_not_closed")
    attempts = sa.select(m.Attempt.id).where(
        m.Attempt.assignment_id == a.id, m.Attempt.status == "submitted"
    )
    if a.results_published_at is None:
        db.execute(
            sa.update(m.Result)
            .where(m.Result.attempt_id.in_(attempts))
            .values(
                published_at=at,
                feedback_text_published=m.Result.feedback_text_draft,
            )
        )
        a.results_published_at = at
    count = db.scalar(
        sa.select(sa.func.count())
        .select_from(m.Result)
        .where(
            m.Result.attempt_id.in_(attempts),
            m.Result.published_at.is_not(None),
        )
    )
    dto = {
        "assignment_id": a.id,
        "published_at": utc(a.results_published_at),
        "published_count": count,
    }
    db.commit()
    return dto


@router.get("/attempts/{attempt_id}/result")
def student_result(attempt_id: UUID, actor: Student, db: Database):
    a, attempt = student_attempt(db, actor, attempt_id)
    result = db.get(m.Result, attempt.id)
    if result is None or result.published_at is None or a.results_published_at is None:
        fail(409, "result_unpublished")
    dto = {
        "attempt_id": attempt.id,
        "assignment_id": a.id,
        "summary": summary(result),
        "published_at": utc(result.published_at),
        "feedback_text": result.feedback_text_published,
    }
    if a.answer_visibility == "after_close_and_publish" and closed(a, now()):
        answers = answer_map(db, attempt.id)
        review = []
        for item in snapshot_items(db, a.id):
            question = question_dto(item)
            question.pop("chapter_id")
            question.update(
                selected_choice_id=answers.get(item.id),
                correct_choice_id=item.correct_choice_id,
            )
            review.append(question)
        dto["review_items"] = review
    return dto


@router.get("/assignments/{assignment_id}/analysis")
def analysis(assignment_id: UUID, actor: Teacher, db: Database):
    a = assignment_scope(db, actor, assignment_id)
    items = snapshot_items(db, a.id)
    recipients = db.scalar(
        sa.select(sa.func.count())
        .select_from(m.Recipient)
        .where(m.Recipient.assignment_id == a.id)
    )
    # Use the same SQL statement snapshot for the submitted denominator and
    # selected counts so concurrent submissions cannot produce negative blanks.
    eligible = (
        sa.select(m.Attempt.id)
        .join(m.Result, m.Result.attempt_id == m.Attempt.id)
        .where(m.Attempt.assignment_id == a.id, m.Attempt.status == "submitted")
        .cte("eligible_submissions")
    )
    submitted_count = sa.select(sa.func.count()).select_from(eligible).scalar_subquery()
    statement = (
        sa.select(
            m.AssignmentItem.id,
            m.Answer.choice_id,
            sa.func.count(m.Answer.choice_id),
            submitted_count,
        )
        .select_from(m.AssignmentItem)
        .outerjoin(
            m.Answer,
            sa.and_(
                m.Answer.item_id == m.AssignmentItem.id,
                m.Answer.attempt_id.in_(sa.select(eligible.c.id)),
            ),
        )
        .where(m.AssignmentItem.assignment_id == a.id)
        .group_by(m.AssignmentItem.id, m.Answer.choice_id)
    )
    submitted = 0
    counts_by_item = defaultdict(Counter)
    for item_id, choice_id, n, submitted in db.execute(statement):
        if choice_id is not None:
            counts_by_item[item_id][choice_id] = n
    chapter_counts = defaultdict(lambda: [0, 0, 0])
    chapter_labels = {}
    item_dto, item_evidence = [], []
    for i in items:
        counts = counts_by_item[i.id]
        right = counts[i.correct_choice_id]
        answered = sum(counts.values())
        wrong = answered - right
        blank = submitted - answered
        chapter_id = str(i.chapter_id)
        tally = chapter_counts[chapter_id]
        tally[0] += right
        tally[1] += wrong
        tally[2] += blank
        chapter_labels[chapter_id] = i.chapter_label_snapshot
        item_dto.append(
            {
                "item_id": i.id,
                "position": i.position,
                "correct_count": right,
                "wrong_count": wrong,
                "unanswered_count": blank,
                "distractors": [
                    {"choice_id": k, "count": n}
                    for k, n in sorted(counts.items())
                    if k != i.correct_choice_id
                ],
            }
        )
        item_evidence.append(
            ItemEvidence(
                str(i.id), i.position, chapter_id, OutcomeCounts(right, wrong, blank)
            )
        )
    chapters = tuple(
        ChapterEvidence(k, chapter_labels[k], OutcomeCounts(*v))
        for k, v in sorted(chapter_counts.items())
    )
    guidance = build_guidance(
        AggregateEvidence(
            role="teacher",
            chapters=chapters,
            items=tuple(item_evidence),
            recipient_count=recipients,
            submitted_count=submitted,
        )
    )
    return {
        "recipient_count": recipients,
        "submitted_count": submitted,
        "items": item_dto,
        "chapters": [
            {
                "chapter_id": c.chapter_id,
                "label": c.label,
                "opportunity_count": c.counts.opportunity_count,
                "correct_count": c.counts.correct_count,
                "wrong_count": c.counts.wrong_count,
                "unanswered_count": c.counts.unanswered_count,
            }
            for c in chapters
        ],
        "suggested_item_ids": list(guidance.suggested_item_ids),
        "has_data": submitted > 0,
    }


@router.get("/me/learning-insights")
def student_insights(actor: Student, db: Database):
    total = sa.func.count()
    right = sa.func.sum(
        sa.case((m.Answer.choice_id == m.AssignmentItem.correct_choice_id, 1), else_=0)
    )
    answered = sa.func.count(m.Answer.choice_id)
    stmt = (
        sa.select(
            m.AssignmentItem.chapter_id,
            sa.func.max(m.AssignmentItem.chapter_label_snapshot),
            total,
            right,
            answered,
        )
        .select_from(m.Attempt)
        .join(m.Result, m.Result.attempt_id == m.Attempt.id)
        .join(m.Assignment, m.Assignment.id == m.Attempt.assignment_id)
        .join(
            m.Member,
            sa.and_(
                m.Member.classroom_id == m.Assignment.classroom_id,
                m.Member.student_id == actor.id,
            ),
        )
        .join(m.AssignmentItem, m.AssignmentItem.assignment_id == m.Assignment.id)
        .outerjoin(
            m.Answer,
            sa.and_(
                m.Answer.attempt_id == m.Attempt.id,
                m.Answer.item_id == m.AssignmentItem.id,
            ),
        )
        .where(
            m.Attempt.student_id == actor.id,
            m.Attempt.status == "submitted",
            m.Member.status == "active",
            m.Result.published_at.is_not(None),
            m.Assignment.results_published_at.is_not(None),
            m.Assignment.answer_visibility == "after_close_and_publish",
            sa.or_(m.Assignment.closed_at.is_not(None), m.Assignment.due_at <= now()),
        )
        .group_by(m.AssignmentItem.chapter_id)
    )
    chapters = tuple(
        ChapterEvidence(str(k), label, OutcomeCounts(c, n - c, t - n))
        for k, label, t, c, n in db.execute(stmt)
    )
    g = build_guidance(AggregateEvidence(role="student", chapters=chapters))
    return {
        "items": [
            {
                "chapter_id": c.chapter_id,
                "label": c.label,
                "graded_count": c.opportunity_count,
                "correct_count": c.correct_count,
                "accuracy": c.accuracy,
                "needs_review": c.needs_review,
            }
            for c in g.chapters
            if c.enough_data
        ],
        "enough_data": g.enough_data,
    }
