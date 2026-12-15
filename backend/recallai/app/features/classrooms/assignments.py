import hashlib
import json
from decimal import ROUND_HALF_UP, Decimal
from uuid import UUID

import sqlalchemy as sa
from fastapi import APIRouter, Response
from fastapi.responses import JSONResponse

from app.features.accounts.router import Database
from app.features.classrooms import models as m
from app.features.classrooms.classes import owned_class, visible_class
from app.features.classrooms.common import (
    Current,
    Page,
    PrivateRoute,
    Student,
    Teacher,
    fail,
    now,
    page_rows,
    paged,
    require_email,
    select_row,
    utc,
)
from app.features.classrooms.exams import chapters_for, exam_items, owned_exam
from app.features.classrooms.schemas import AnswersWrite, AssignmentWrite

router = APIRouter(tags=["assignments"], route_class=PrivateRoute)


def assignment_scope(db, actor, assignment_id, *, lock=False):
    stmt = sa.select(m.Assignment).where(m.Assignment.id == assignment_id)
    if actor.teacher:
        stmt = stmt.join(
            m.Classroom, m.Classroom.id == m.Assignment.classroom_id
        ).where(
            m.Classroom.owner_id == actor.id,
        )
    else:
        require_email(actor)
        stmt = (
            stmt.join(m.Recipient, m.Recipient.assignment_id == m.Assignment.id)
            .join(
                m.Member,
                sa.and_(
                    m.Member.classroom_id == m.Assignment.classroom_id,
                    m.Member.student_id == m.Recipient.student_id,
                ),
            )
            .where(m.Recipient.student_id == actor.id, m.Member.status == "active")
        )
    if lock:
        stmt = stmt.with_for_update(of=m.Assignment).execution_options(
            populate_existing=True
        )
    assignment = db.scalar(stmt)
    if assignment is None:
        fail(404, "assignment_not_found")
    return assignment


def attempt_for_assignment(db, assignment_id, student_id):
    return db.scalar(
        sa.select(m.Attempt).where(
            m.Attempt.assignment_id == assignment_id,
            m.Attempt.student_id == student_id,
        )
    )


def student_attempt(db, actor, attempt_id, *, lock=False):
    stmt = sa.select(m.Attempt).where(
        m.Attempt.id == attempt_id, m.Attempt.student_id == actor.id
    )
    attempt = db.scalar(stmt)
    if attempt is None:
        fail(404, "attempt_not_found")
    assignment = assignment_scope(db, actor, attempt.assignment_id, lock=lock)
    if lock:
        # Refresh after the assignment lock; another request may have saved or
        # submitted since the initial ownership lookup.
        attempt = select_row(db, stmt, True)
        if attempt is None:
            fail(404, "attempt_not_found")
    return assignment, attempt


def snapshot_items(db, assignment_id):
    return list(
        db.scalars(
            sa.select(m.AssignmentItem)
            .where(
                m.AssignmentItem.assignment_id == assignment_id,
            )
            .order_by(m.AssignmentItem.position)
        )
    )


def item_count(db, assignment_id):
    return db.scalar(
        sa.select(sa.func.count())
        .select_from(m.AssignmentItem)
        .where(
            m.AssignmentItem.assignment_id == assignment_id,
        )
    )


def closed(assignment, at):
    return assignment.closed_at is not None or at >= utc(assignment.due_at)


def student_state(assignment, attempt, at):
    if attempt is not None and attempt.status == "submitted":
        return (
            "released" if assignment.results_published_at is not None else "submitted"
        )
    if closed(assignment, at):
        return "expired"
    if at < utc(assignment.opens_at):
        return "not_open"
    return "in_progress" if attempt is not None else "available"


def assignment_dto(assignment, count, actor, *, attempt=None, at=None):
    dto = {
        "id": assignment.id,
        "classroom_id": assignment.classroom_id,
        "exam_id": assignment.exam_id,
        "title": assignment.title,
        "kind": assignment.kind,
        "opens_at": utc(assignment.opens_at),
        "due_at": utc(assignment.due_at),
        "closed_at": utc(assignment.closed_at),
        "attempt_limit": assignment.attempt_limit,
        "answer_visibility": assignment.answer_visibility,
        "question_count": count,
        "results_published_at": utc(assignment.results_published_at),
    }
    if not actor.teacher:
        dto["student_state"] = student_state(assignment, attempt, at)
    return dto


def stable_hash(data):
    return hashlib.sha256(
        json.dumps(data, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()


def content_snapshot(content):
    # Deliberate DTO allowlist; no source metadata, teacher warnings, or answer key
    # can travel from a source exam item into the student's question.
    def blocks(rows):
        return [
            {
                k: row[k]
                for k in (
                    "type",
                    "text",
                    "data",
                    "alt",
                    "rows",
                    "geometry",
                    "use_rebuilt",
                    "rebuilt_svg",
                )
                if k in row
            }
            for row in rows
        ]

    return {
        "blocks": blocks(content["blocks"]),
        "choices": [
            {"id": choice["id"], "blocks": blocks(choice["blocks"])}
            for choice in content["choices"]
        ],
    }


@router.get("/classrooms/{classroom_id}/assignments")
def list_assignments(classroom_id: UUID, actor: Current, db: Database, page: Page):
    visible_class(db, actor, classroom_id)
    count = (
        sa.select(sa.func.count())
        .select_from(m.AssignmentItem)
        .where(
            m.AssignmentItem.assignment_id == m.Assignment.id,
        )
        .correlate(m.Assignment)
        .scalar_subquery()
    )
    if actor.teacher:
        stmt = sa.select(m.Assignment, count)
    else:
        stmt = (
            sa.select(m.Assignment, count, m.Attempt)
            .join(m.Recipient, m.Recipient.assignment_id == m.Assignment.id)
            .outerjoin(
                m.Attempt,
                sa.and_(
                    m.Attempt.assignment_id == m.Assignment.id,
                    m.Attempt.student_id == actor.id,
                ),
            )
            .where(m.Recipient.student_id == actor.id)
        )
    stmt = stmt.where(m.Assignment.classroom_id == classroom_id).order_by(
        m.Assignment.created_at.desc(),
        m.Assignment.id,
    )
    rows, total = page_rows(db, stmt, page)
    at = now()
    return paged(
        [
            assignment_dto(
                row[0], row[1], actor, attempt=None if actor.teacher else row[2], at=at
            )
            for row in rows
        ],
        total,
    )


@router.post("/classrooms/{classroom_id}/assignments", status_code=201)
def create_assignment(
    classroom_id: UUID,
    body: AssignmentWrite,
    actor: Teacher,
    db: Database,
    response: Response,
):
    room = owned_class(db, actor, classroom_id, lock=True)
    digest = stable_hash(body.model_dump(mode="json", exclude={"publish_key"}))
    existing = db.scalar(
        sa.select(m.Assignment).where(
            m.Assignment.classroom_id == classroom_id,
            m.Assignment.publish_key == body.publish_key,
        )
    )
    if existing is not None:
        if existing.publish_request_hash != digest:
            fail(409, "publish_key_conflict")
        response.status_code = 200
        return assignment_dto(existing, item_count(db, existing.id), actor)
    if room.status != "active":
        fail(409, "classroom_inactive")
    exam = owned_exam(db, actor, body.exam_id, lock=True)
    if exam.revision != body.exam_revision:
        fail(409, "stale_revision")
    roster = list(
        db.scalars(
            sa.select(m.Member.student_id)
            .where(
                m.Member.classroom_id == classroom_id,
                m.Member.status == "active",
            )
            .order_by(m.Member.student_id)
        )
    )
    if not roster:
        fail(409, "empty_classroom")
    source_items = {row.id: row for row in exam_items(db, exam.id)}
    chosen_ids = (
        body.exam_item_ids if body.exam_item_ids is not None else list(source_items)
    )
    if not chosen_ids or any(i not in source_items for i in chosen_ids):
        fail(422, "invalid_exam_item")
    chosen = [source_items[i] for i in chosen_ids]
    invalid = [
        str(row.id)
        for row in chosen
        if row.question_json.get("answer_source")
        not in ("printed_key", "user_confirmed")
        or row.question_json.get("correct_choice_id")
        not in {c["id"] for c in row.question_json["choices"]}
    ]
    if invalid:
        return JSONResponse(
            status_code=409,
            content={"detail": "missing_answer_keys", "missing_exam_item_ids": invalid},
        )
    at = now()
    opens_at = body.opens_at or at
    if body.due_at <= opens_at or body.due_at <= at:
        fail(422, "invalid_assignment_window")
    chapters = chapters_for(
        db, actor, {exam.chapter_id, *(item.chapter_id for item in chosen)}
    )
    assignment = m.Assignment(
        classroom_id=classroom_id,
        exam_id=exam.id,
        title=body.title,
        chapter_label_snapshot=chapters[exam.chapter_id].name,
        kind=body.kind,
        opens_at=opens_at,
        due_at=body.due_at,
        attempt_limit=body.attempt_limit,
        answer_visibility=body.answer_visibility,
        publish_key=body.publish_key,
        publish_request_hash=digest,
        created_at=at,
    )
    db.add(assignment)
    db.flush()
    db.add_all(
        m.Recipient(assignment_id=assignment.id, student_id=student_id)
        for student_id in roster
    )
    db.add_all(
        m.AssignmentItem(
            assignment_id=assignment.id,
            position=position,
            chapter_id=row.chapter_id,
            chapter_label_snapshot=chapters[row.chapter_id].name,
            content_json=content_snapshot(row.question_json),
            correct_choice_id=row.question_json["correct_choice_id"],
        )
        for position, row in enumerate(chosen, 1)
    )
    result = assignment_dto(assignment, len(chosen), actor)
    db.commit()
    return result


@router.get("/assignments/{assignment_id}")
def get_assignment(assignment_id: UUID, actor: Current, db: Database):
    a = assignment_scope(db, actor, assignment_id)
    attempt = (
        None if actor.teacher else attempt_for_assignment(db, assignment_id, actor.id)
    )
    return assignment_dto(
        a, item_count(db, assignment_id), actor, attempt=attempt, at=now()
    )


@router.post("/assignments/{assignment_id}/close")
def close_assignment(assignment_id: UUID, actor: Teacher, db: Database):
    a = assignment_scope(db, actor, assignment_id, lock=True)
    if a.closed_at is None:
        a.closed_at = now()
    result = assignment_dto(a, item_count(db, assignment_id), actor)
    db.commit()
    return result


def before_write(a, at):
    if closed(a, at):
        fail(409, "assignment_closed")
    if at < utc(a.opens_at):
        fail(409, "assignment_not_open")


def receipt(attempt, *, expired=False):
    return {
        "id": attempt.id,
        "assignment_id": attempt.assignment_id,
        "attempt_no": attempt.attempt_no,
        "status": "expired" if expired else "submitted",
        "submitted_at": utc(attempt.submitted_at),
        "revision": attempt.revision,
    }


def answer_map(db, attempt_id):
    return dict(
        db.execute(
            sa.select(m.Answer.item_id, m.Answer.choice_id).where(
                m.Answer.attempt_id == attempt_id
            )
        ).all()
    )


def answer_rows(answers):
    return [{"item_id": k, "choice_id": v} for k, v in sorted(answers.items())]


def question_dto(item):
    return {
        "id": item.id,
        "position": item.position,
        "chapter_id": item.chapter_id,
        **content_snapshot(item.content_json),
    }


def attempt_view(a, attempt, db, at):
    return {
        "id": attempt.id,
        "assignment_id": a.id,
        "attempt_no": attempt.attempt_no,
        "status": "in_progress",
        "started_at": utc(attempt.started_at),
        "revision": attempt.revision,
        "answers": answer_rows(answer_map(db, attempt.id)),
        "items": [question_dto(i) for i in snapshot_items(db, a.id)],
        "server_now": at,
        "due_at": utc(a.due_at),
    }


@router.post("/assignments/{assignment_id}/attempts", status_code=201)
def start_attempt(
    assignment_id: UUID, actor: Student, db: Database, response: Response
):
    a = assignment_scope(db, actor, assignment_id, lock=True)
    attempt = attempt_for_assignment(db, a.id, actor.id)
    if attempt is not None and attempt.status == "submitted":
        response.status_code = 200
        return receipt(attempt)
    at = now()
    before_write(a, at)
    if attempt is not None:
        response.status_code = 200
        return attempt_view(a, attempt, db, at)
    attempt = m.Attempt(
        assignment_id=a.id,
        student_id=actor.id,
        attempt_no=1,
        status="in_progress",
        revision=0,
        started_at=at,
    )
    db.add(attempt)
    db.flush()
    result = attempt_view(a, attempt, db, at)
    db.commit()
    return result


@router.get("/attempts/{attempt_id}")
def get_attempt(attempt_id: UUID, actor: Student, db: Database):
    a, attempt = student_attempt(db, actor, attempt_id)
    at = now()
    if attempt.status == "submitted":
        return receipt(attempt)
    if closed(a, at):
        return receipt(attempt, expired=True)
    before_write(a, at)
    return attempt_view(a, attempt, db, at)


def validate_answers(body, items):
    accepted = {i.id: {c["id"] for c in i.content_json["choices"]} for i in items}
    choices = {r.item_id: r.choice_id for r in body.answers}
    if any(
        k not in accepted or choice not in accepted[k] for k, choice in choices.items()
    ):
        fail(422, "invalid_answer")
    return choices


def replace_answers(db, attempt, answers):
    db.execute(sa.delete(m.Answer).where(m.Answer.attempt_id == attempt.id))
    db.add_all(
        m.Answer(attempt_id=attempt.id, item_id=k, choice_id=v)
        for k, v in answers.items()
    )
    attempt.revision += 1


def check_revision(attempt, body):
    if attempt.revision != body.expected_revision:
        fail(409, "stale_revision")


@router.put("/attempts/{attempt_id}/answers")
def save_attempt(attempt_id: UUID, body: AnswersWrite, actor: Student, db: Database):
    a, attempt = student_attempt(db, actor, attempt_id, lock=True)
    if attempt.status == "submitted":
        fail(409, "attempt_already_submitted")
    at = now()
    before_write(a, at)
    check_revision(attempt, body)
    choices = validate_answers(body, snapshot_items(db, a.id))
    replace_answers(db, attempt, choices)
    result = {"revision": attempt.revision, "saved_at": at}
    db.commit()
    return result


def grade(items, choices):
    right = sum(choices.get(i.id) == i.correct_choice_id for i in items)
    answered = sum(i.id in choices for i in items)
    return {
        "correct_count": right,
        "graded_count": len(items),
        "wrong_count": answered - right,
        "unanswered_count": len(items) - answered,
        "score_percent": (Decimal(100 * right) / len(items)).quantize(
            Decimal("0.01"), rounding=ROUND_HALF_UP
        ),
    }


@router.post("/attempts/{attempt_id}/submit")
def submit_attempt(attempt_id: UUID, body: AnswersWrite, actor: Student, db: Database):
    a, attempt = student_attempt(db, actor, attempt_id, lock=True)
    answer_hash = stable_hash(
        sorted((str(row.item_id), row.choice_id) for row in body.answers)
    )
    if attempt.status == "submitted":
        if attempt.finalized_answers_hash != answer_hash:
            fail(409, "attempt_already_submitted")
        return receipt(attempt)
    at = now()
    before_write(a, at)
    check_revision(attempt, body)
    items = snapshot_items(db, a.id)
    choices = validate_answers(body, items)
    replace_answers(db, attempt, choices)
    attempt.status = "submitted"
    attempt.submitted_at = at
    attempt.finalized_answers_hash = answer_hash
    db.add(m.Result(attempt_id=attempt.id, graded_at=at, **grade(items, choices)))
    result = receipt(attempt)
    db.commit()
    return result
