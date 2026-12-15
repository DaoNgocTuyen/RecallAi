from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Annotated

import sqlalchemy as sa
from fastapi import Depends, HTTPException, Query
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.routing import APIRoute

from app.features.accounts.models import User
from app.features.accounts.router import Database, Identity


def fail(code, detail):
    raise HTTPException(code, detail)


class PrivateRoute(APIRoute):
    def get_route_handler(self):
        route = super().get_route_handler()

        async def guarded(request):
            try:
                response = await route(request)
            except RequestValidationError:
                return JSONResponse(
                    {"detail": "invalid_input"}, 422, {"Cache-Control": "no-store"}
                )
            except HTTPException as exc:
                exc.headers = {**(exc.headers or {}), "Cache-Control": "no-store"}
                raise
            response.headers["Cache-Control"] = "no-store"
            return response

        return guarded


def now():
    return datetime.now(UTC)


def utc(value):
    if value is None:
        return None
    return value.astimezone(UTC) if value.tzinfo else value.replace(tzinfo=UTC)


@dataclass(frozen=True)
class Actor:
    profile: User
    email: str | None

    @property
    def id(self):
        return self.profile.id

    @property
    def teacher(self):
        return self.profile.preferred_workspace == "teacher"


def current_actor(identity: Identity, db: Database):
    profile = db.get(User, identity.user_id)
    if profile is None or profile.workspace_selected_at is None:
        fail(403, "workspace_required")
    return Actor(profile, identity.verified_email)


Current = Annotated[Actor, Depends(current_actor)]


def teacher_only(actor: Current):
    if not actor.teacher:
        fail(403, "teacher_workspace_required")
    return actor


Teacher = Annotated[Actor, Depends(teacher_only)]


def student_only(actor: Current):
    if actor.teacher:
        fail(403, "student_workspace_required")
    require_email(actor)
    return actor


Student = Annotated[Actor, Depends(student_only)]


def require_email(actor):
    if not actor.email:
        fail(403, "verified_email_required")
    return actor.email


def actor_lock(db, actor):
    db.scalar(sa.select(User.id).where(User.id == actor.id).with_for_update())


@dataclass(frozen=True)
class Window:
    offset: int
    limit: int


def limit_window(offset: int = Query(0, ge=0), limit: int = Query(20, ge=1, le=50)):
    return Window(offset, limit)


Page = Annotated[Window, Depends(limit_window)]


def page_rows(db, statement, window):
    total = db.scalar(
        sa.select(sa.func.count()).select_from(statement.order_by(None).subquery())
    )
    rows = db.execute(statement.offset(window.offset).limit(window.limit)).all()
    return rows, total


def paged(items, total):
    return {"items": items, "total": total}


def select_row(db, stmt, lock=False):
    if lock:
        stmt = stmt.with_for_update().execution_options(populate_existing=True)
    return db.scalar(stmt)
