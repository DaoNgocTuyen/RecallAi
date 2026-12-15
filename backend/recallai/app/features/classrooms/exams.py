import unicodedata
from uuid import UUID

import sqlalchemy as sa
from fastapi import APIRouter, Query, Response

from app.features.accounts.router import Database
from app.features.classrooms import models as m
from app.features.classrooms.common import (
    Page,
    PrivateRoute,
    Teacher,
    actor_lock,
    fail,
    now,
    page_rows,
    paged,
    select_row,
    utc,
)
from app.features.classrooms.schemas import ChapterWrite, ExamUpdate, ExamWrite

router = APIRouter(tags=["exam-bank"], route_class=PrivateRoute)


def chapters_for(db, actor, ids):
    found = {
        row.id: row
        for row in db.scalars(
            sa.select(m.Chapter).where(
                m.Chapter.owner_id == actor.id, m.Chapter.id.in_(ids)
            )
        )
    }
    if set(found) != set(ids):
        fail(404, "chapter_not_found")
    return found


def owned_exam(db, actor, exam_id, *, lock=False):
    exam = select_row(
        db,
        sa.select(m.Exam).where(
            m.Exam.id == exam_id,
            m.Exam.owner_id == actor.id,
            m.Exam.archived_at.is_(None),
        ),
        lock,
    )
    if exam is None:
        fail(404, "exam_not_found")
    return exam


def exam_items(db, exam_id):
    return list(
        db.scalars(
            sa.select(m.ExamItem)
            .where(m.ExamItem.exam_id == exam_id)
            .order_by(m.ExamItem.position)
        )
    )


def detail(exam, items):
    return {
        "id": exam.id,
        "title": exam.title,
        "chapter_id": exam.chapter_id,
        "revision": exam.revision,
        "items": [
            {
                **row.question_json,
                "id": row.id,
                "position": row.position,
                "chapter_id": row.chapter_id,
                "source_name": row.source_name,
                "page": row.page,
            }
            for row in items
        ],
    }


def item_values(model, exam, position):
    return {
        "position": position,
        "chapter_id": model.chapter_id or exam.chapter_id,
        "source_name": model.source_name,
        "page": model.page,
        "question_json": model.model_dump(
            mode="json",
            exclude={"id", "chapter_id", "source_name", "number", "page"},
        ),
    }


@router.get("/exam-chapters")
def list_chapters(actor: Teacher, db: Database, page: Page):
    stmt = (
        sa.select(m.Chapter)
        .where(m.Chapter.owner_id == actor.id)
        .order_by(m.Chapter.normalized_name, m.Chapter.id)
    )
    rows, total = page_rows(db, stmt, page)
    return paged([{"id": c.id, "name": c.name} for (c,) in rows], total)


@router.post("/exam-chapters", status_code=201)
def create_chapter(
    body: ChapterWrite, actor: Teacher, db: Database, response: Response
):
    key = " ".join(unicodedata.normalize("NFKC", body.name).casefold().split())
    actor_lock(db, actor)
    chapter = db.scalar(
        sa.select(m.Chapter).where(
            m.Chapter.owner_id == actor.id, m.Chapter.normalized_name == key
        )
    )
    if chapter is not None:
        response.status_code = 200
        return {"id": chapter.id, "name": chapter.name}
    chapter = m.Chapter(owner_id=actor.id, name=body.name, normalized_name=key)
    db.add(chapter)
    db.flush()
    result = {"id": chapter.id, "name": chapter.name}
    db.commit()
    return result


@router.get("/exams")
def list_exams(
    actor: Teacher,
    db: Database,
    page: Page,
    q: str = Query("", max_length=200),
    chapter_id: UUID | None = None,
):
    count = (
        sa.select(sa.func.count())
        .select_from(m.ExamItem)
        .where(
            m.ExamItem.exam_id == m.Exam.id,
        )
        .correlate(m.Exam)
        .scalar_subquery()
    )
    stmt = sa.select(m.Exam, count).where(
        m.Exam.owner_id == actor.id, m.Exam.archived_at.is_(None)
    )
    if q.strip():
        stmt = stmt.where(m.Exam.title.icontains(q.strip(), autoescape=True))
    if chapter_id is not None:
        stmt = stmt.where(m.Exam.chapter_id == chapter_id)
    rows, total = page_rows(
        db, stmt.order_by(m.Exam.updated_at.desc(), m.Exam.id), page
    )
    return paged(
        [
            {
                "id": e.id,
                "title": e.title,
                "chapter_id": e.chapter_id,
                "revision": e.revision,
                "item_count": n,
                "updated_at": utc(e.updated_at),
            }
            for e, n in rows
        ],
        total,
    )


@router.post("/exams", status_code=201)
def create_exam(body: ExamWrite, actor: Teacher, db: Database):
    chapters_for(
        db,
        actor,
        {body.chapter_id, *(item.chapter_id for item in body.items if item.chapter_id)},
    )
    exam = m.Exam(owner_id=actor.id, title=body.title, chapter_id=body.chapter_id)
    db.add(exam)
    db.flush()
    items = [
        m.ExamItem(exam_id=exam.id, **item_values(item, exam, p))
        for p, item in enumerate(body.items, 1)
    ]
    db.add_all(items)
    db.flush()
    result = detail(exam, items)
    db.commit()
    return result


@router.get("/exams/{exam_id}")
def get_exam(exam_id: UUID, actor: Teacher, db: Database):
    # One statement keeps the revision and item order on the same snapshot
    # even if another tab commits edits while this request is reading.
    rows = db.execute(
        sa.select(m.Exam, m.ExamItem)
        .outerjoin(m.ExamItem, m.ExamItem.exam_id == m.Exam.id)
        .where(
            m.Exam.id == exam_id,
            m.Exam.owner_id == actor.id,
            m.Exam.archived_at.is_(None),
        )
        .order_by(m.ExamItem.position)
    ).all()
    if not rows:
        fail(404, "exam_not_found")
    return detail(rows[0][0], [row for _, row in rows if row is not None])


@router.put("/exams/{exam_id}")
def update_exam(exam_id: UUID, body: ExamUpdate, actor: Teacher, db: Database):
    exam = owned_exam(db, actor, exam_id, lock=True)
    if exam.revision != body.expected_revision:
        fail(409, "stale_revision")
    chapters_for(
        db,
        actor,
        {body.chapter_id, *(item.chapter_id for item in body.items if item.chapter_id)},
    )
    previous = {row.id: row for row in exam_items(db, exam.id)}
    retained = {item.id for item in body.items if item.id is not None}
    if not retained <= set(previous):
        fail(422, "invalid_exam_item")
    # Move old rows outside 1..200 before reassigning unique positions. The
    # intermediate state is never committed, and readers see the old revision.
    db.execute(
        sa.update(m.ExamItem)
        .where(m.ExamItem.exam_id == exam.id)
        .values(position=m.ExamItem.position + 200)
    )
    for old_id in previous.keys() - retained:
        db.delete(previous[old_id])
    db.flush()
    exam.title = body.title
    exam.chapter_id = body.chapter_id
    exam.revision += 1
    exam.updated_at = now()
    new_order = []
    for pos, item in enumerate(body.items, 1):
        values = item_values(item, exam, pos)
        if item.id is None:
            row = m.ExamItem(exam_id=exam.id, **values)
            db.add(row)
        else:
            row = previous[item.id]
            for key, value in values.items():
                setattr(row, key, value)
        new_order.append(row)
    db.flush()
    result = detail(exam, new_order)
    db.commit()
    return result
