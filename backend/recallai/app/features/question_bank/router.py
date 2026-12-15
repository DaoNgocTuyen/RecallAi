import hashlib
import json
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, Response
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError, OperationalError

from app.features.accounts.models import User
from app.features.accounts.router import Database, VerifiedUser
from app.features.question_bank.models import BankQuestion as Row
from app.features.question_bank.schemas import Batch, Entry

router = APIRouter(prefix="/question-bank", tags=["question-bank"])


def bank_owner(user_id: VerifiedUser, db: Database, response: Response) -> UUID:
    response.headers["Cache-Control"] = "no-store"
    try:
        profile = db.get(User, user_id)
    except OperationalError:
        raise HTTPException(503, "database_unavailable") from None
    if profile is None or profile.workspace_selected_at is None:
        raise HTTPException(403, "workspace_required")
    return user_id


Owner = Annotated[UUID, Depends(bank_owner)]


def prepare(entry: Entry):
    q = entry.question

    def readable(block):
        return " ".join(
            [block.text, block.alt, *[cell for row in block.rows for cell in row]]
        ).strip()

    stem = " ".join(readable(b) for b in q.blocks).strip()
    terms = [
        stem,
        entry.topic,
        entry.source,
        *[readable(b) for c in q.choices for b in c.blocks],
    ]
    content = q.model_dump(mode="json", exclude_none=True)
    identity = {k: content.get(k) for k in ("blocks", "choices", "correct_choice_id")}
    fingerprint = hashlib.sha256(
        json.dumps(identity, sort_keys=True, ensure_ascii=False).encode()
    ).hexdigest()
    return {
        "source": entry.source,
        "topic": entry.topic.strip(),
        "content": content,
        "preview": stem[:240] or "Câu hỏi bằng hình",
        "search_text": " ".join(terms).casefold(),
        "fingerprint": fingerprint,
        "has_answer": q.correct_choice_id is not None,
    }


def owned(db, owner, question_id):
    row = db.scalar(select(Row).where(Row.owner_id == owner, Row.id == question_id))
    if row is None:
        raise HTTPException(404, "question_not_found")
    return row


def detail(row):
    return {
        "source": row.source,
        "topic": row.topic,
        "question": {**row.content, "id": str(row.id)},
    }


@router.get("")
def list_questions(
    owner: Owner,
    db: Database,
    q: str = Query("", max_length=200),
    answered: bool | None = None,
    offset: int = Query(0, ge=0),
    limit: int = Query(20, ge=1, le=50),
):
    conditions = [Row.owner_id == owner]
    if q.strip():
        conditions.append(
            Row.search_text.contains(q.strip().casefold(), autoescape=True)
        )
    if answered is not None:
        conditions.append(Row.has_answer == answered)
    total = db.scalar(select(func.count()).select_from(Row).where(*conditions))
    items = (
        db.execute(
            select(Row.id, Row.preview, Row.source, Row.topic, Row.has_answer)
            .where(*conditions)
            .order_by(Row.updated_at.desc(), Row.id)
            .offset(offset)
            .limit(limit)
        )
        .mappings()
        .all()
    )
    return {"items": [dict(item) for item in items], "total": total}


@router.post("")
def save_questions(body: Batch, owner: Owner, db: Database):
    added = 0
    for entry in body.items:
        values = prepare(entry)
        try:
            with db.begin_nested():
                db.add(Row(owner_id=owner, **values))
                db.flush()
            added += 1
        except IntegrityError:
            if not db.scalar(
                select(Row.id).where(
                    Row.owner_id == owner, Row.fingerprint == values["fingerprint"]
                )
            ):
                raise
    db.commit()
    return {"added": added, "duplicates": len(body.items) - added}


@router.get("/{question_id}")
def get_question(question_id: UUID, owner: Owner, db: Database):
    return detail(owned(db, owner, question_id))


@router.put("/{question_id}")
def update_question(question_id: UUID, body: Entry, owner: Owner, db: Database):
    row = owned(db, owner, question_id)
    for key, value in prepare(body).items():
        setattr(row, key, value)
    result = detail(row)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "duplicate_question") from None
    return result


@router.delete("/{question_id}", status_code=204)
def delete_question(question_id: UUID, owner: Owner, db: Database):
    db.delete(owned(db, owner, question_id))
    db.commit()
