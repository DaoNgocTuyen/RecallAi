from datetime import timedelta
from uuid import UUID

import sqlalchemy as sa
from fastapi import APIRouter, Response

from app.features.accounts.models import User
from app.features.accounts.router import Database
from app.features.classrooms import models as m
from app.features.classrooms.common import (
    Current,
    Page,
    PrivateRoute,
    Student,
    Teacher,
    actor_lock,
    fail,
    now,
    page_rows,
    paged,
    require_email,
    select_row,
    utc,
)
from app.features.classrooms.schemas import ClassroomWrite, InviteWrite, normalize_gmail

router = APIRouter(tags=["classrooms"], route_class=PrivateRoute)


def owned_class(db, actor, classroom_id, *, lock=False):
    classroom = select_row(
        db,
        sa.select(m.Classroom).where(
            m.Classroom.id == classroom_id, m.Classroom.owner_id == actor.id
        ),
        lock,
    )
    if classroom is None:
        fail(404, "classroom_not_found")
    return classroom


def visible_class(db, actor, classroom_id):
    if actor.teacher:
        return owned_class(db, actor, classroom_id)
    require_email(actor)
    classroom = db.scalar(
        sa.select(m.Classroom)
        .join(m.Member, m.Member.classroom_id == m.Classroom.id)
        .where(
            m.Classroom.id == classroom_id,
            m.Member.student_id == actor.id,
            m.Member.status == "active",
        )
    )
    if classroom is None:
        fail(404, "classroom_not_found")
    return classroom


def classroom_dto(classroom, owner_name):
    return {
        "id": classroom.id,
        "name": classroom.name,
        "description": classroom.description,
        "owner_id": classroom.owner_id,
        "owner_name": owner_name,
        "status": classroom.status,
        "created_at": utc(classroom.created_at),
    }


def invite_status(invite, at):
    if invite.status == "pending" and utc(invite.expires_at) <= at:
        return "expired"
    return invite.status


def teacher_invite(invite, at):
    return {
        "id": invite.id,
        "classroom_id": invite.classroom_id,
        "email": invite.email_normalized,
        "status": invite_status(invite, at),
        "expires_at": utc(invite.expires_at),
        "created_at": utc(invite.created_at),
    }


def student_invite(invite, classroom, owner_name, at):
    return {
        "id": invite.id,
        "classroom_id": invite.classroom_id,
        "classroom_name": classroom.name,
        "owner_name": owner_name,
        "status": invite_status(invite, at),
        "expires_at": utc(invite.expires_at),
    }


@router.get("/classrooms")
def list_classrooms(actor: Current, db: Database, page: Page):
    stmt = sa.select(m.Classroom, User.full_name).join(
        User, User.id == m.Classroom.owner_id
    )
    if actor.teacher:
        stmt = stmt.where(m.Classroom.owner_id == actor.id)
    else:
        require_email(actor)
        stmt = stmt.join(m.Member, m.Member.classroom_id == m.Classroom.id).where(
            m.Member.student_id == actor.id,
            m.Member.status == "active",
        )
    rows, total = page_rows(
        db, stmt.order_by(m.Classroom.created_at.desc(), m.Classroom.id), page
    )
    return paged([classroom_dto(c, owner) for c, owner in rows], total)


@router.post("/classrooms", status_code=201)
def create_classroom(body: ClassroomWrite, actor: Teacher, db: Database):
    classroom = m.Classroom(
        owner_id=actor.id, name=body.name, description=body.description.strip()
    )
    db.add(classroom)
    db.flush()
    result = classroom_dto(classroom, actor.profile.full_name)
    db.commit()
    return result


@router.get("/classrooms/{classroom_id}")
def get_classroom(classroom_id: UUID, actor: Current, db: Database):
    classroom = visible_class(db, actor, classroom_id)
    return classroom_dto(classroom, db.get(User, classroom.owner_id).full_name)


@router.get("/classrooms/{classroom_id}/members")
def list_members(classroom_id: UUID, actor: Teacher, db: Database, page: Page):
    owned_class(db, actor, classroom_id)
    stmt = (
        sa.select(m.Member, User.full_name)
        .join(User, User.id == m.Member.student_id)
        .where(m.Member.classroom_id == classroom_id)
        .order_by(m.Member.joined_at.desc(), m.Member.student_id)
    )
    rows, total = page_rows(db, stmt, page)
    return paged(
        [
            {
                "student_id": row.student_id,
                "full_name": name,
                "joined_at": utc(row.joined_at),
                "status": row.status,
            }
            for row, name in rows
        ],
        total,
    )


@router.get("/classrooms/{classroom_id}/invitations")
def list_class_invites(classroom_id: UUID, actor: Teacher, db: Database, page: Page):
    owned_class(db, actor, classroom_id)
    stmt = (
        sa.select(m.Invitation)
        .where(m.Invitation.classroom_id == classroom_id)
        .order_by(
            m.Invitation.created_at.desc(),
            m.Invitation.id,
        )
    )
    rows, total = page_rows(db, stmt, page)
    at = now()
    return paged([teacher_invite(row, at) for (row,) in rows], total)


@router.post("/classrooms/{classroom_id}/invitations", status_code=201)
def create_invite(
    classroom_id: UUID,
    body: InviteWrite,
    actor: Teacher,
    db: Database,
    response: Response,
):
    # All invitation mutations lock their owning class. Locking the teacher first also
    # serializes the per-owner quota across different classes.
    actor_lock(db, actor)
    classroom = owned_class(db, actor, classroom_id, lock=True)
    if classroom.status != "active":
        fail(409, "classroom_inactive")
    at = now()
    invite = db.scalar(
        sa.select(m.Invitation).where(
            m.Invitation.classroom_id == classroom_id,
            m.Invitation.email_normalized == body.email,
            m.Invitation.status == "pending",
        )
    )
    if invite and invite_status(invite, at) == "pending":
        response.status_code = 200
        return teacher_invite(invite, at)
    recent_class = db.scalar(
        sa.select(sa.func.count())
        .select_from(m.Invitation)
        .where(
            m.Invitation.classroom_id == classroom_id,
            m.Invitation.created_at > at - timedelta(hours=1),
        )
    )
    recent_owner = db.scalar(
        sa.select(sa.func.count())
        .select_from(m.Invitation)
        .join(m.Classroom)
        .where(
            m.Classroom.owner_id == actor.id,
            m.Invitation.created_at > at - timedelta(days=1),
        )
    )
    if recent_class >= 30 or recent_owner >= 100:
        fail(429, "invite_rate_limited")
    if invite is not None:
        invite.status = "expired"
        invite.responded_at = at
        db.flush()
    invite = m.Invitation(
        classroom_id=classroom_id,
        email_normalized=body.email,
        status="pending",
        created_at=at,
        expires_at=at + timedelta(days=7),
    )
    db.add(invite)
    db.flush()
    result = teacher_invite(invite, at)
    db.commit()
    return result


@router.post("/classrooms/{classroom_id}/invitations/{invitation_id}/revoke")
def revoke_invite(
    classroom_id: UUID, invitation_id: UUID, actor: Teacher, db: Database
):
    owned_class(db, actor, classroom_id, lock=True)
    invite = db.scalar(
        sa.select(m.Invitation).where(
            m.Invitation.id == invitation_id,
            m.Invitation.classroom_id == classroom_id,
        )
    )
    if invite is None:
        fail(404, "invitation_not_found")
    at = now()
    if invite.status == "pending":
        invite.status = (
            "revoked" if invite_status(invite, at) == "pending" else "expired"
        )
        invite.responded_at = at
    result = teacher_invite(invite, at)
    db.commit()
    return result


def student_gmail(actor):
    try:
        return normalize_gmail(require_email(actor))
    except ValueError:
        fail(403, "verified_gmail_required")


@router.get("/me/classroom-invitations")
def list_my_invites(actor: Student, db: Database, page: Page):
    email = student_gmail(actor)
    stmt = (
        sa.select(m.Invitation, m.Classroom, User.full_name)
        .join(m.Classroom, m.Classroom.id == m.Invitation.classroom_id)
        .join(User, User.id == m.Classroom.owner_id)
        .where(m.Invitation.email_normalized == email)
        .order_by(m.Invitation.created_at.desc(), m.Invitation.id)
    )
    rows, total = page_rows(db, stmt, page)
    at = now()
    return paged(
        [student_invite(row, room, name, at) for row, room, name in rows], total
    )


def locked_invite(db, actor, invitation_id):
    email = student_gmail(actor)
    classroom_id = db.scalar(
        sa.select(m.Invitation.classroom_id).where(
            m.Invitation.id == invitation_id,
            m.Invitation.email_normalized == email,
        )
    )
    if classroom_id is None:
        fail(404, "invitation_not_found")
    classroom = select_row(
        db, sa.select(m.Classroom).where(m.Classroom.id == classroom_id), True
    )
    invite = select_row(
        db,
        sa.select(m.Invitation).where(
            m.Invitation.id == invitation_id,
            m.Invitation.email_normalized == email,
        ),
        True,
    )
    if invite is None or classroom is None:
        fail(404, "invitation_not_found")
    return classroom, invite


@router.post("/me/classroom-invitations/{invitation_id}/accept")
def accept_invite(invitation_id: UUID, actor: Student, db: Database):
    classroom, invite = locked_invite(db, actor, invitation_id)
    at = now()
    if invite.status == "accepted":
        if invite.accepted_by_user_id != actor.id:
            fail(409, "invite_inactive")
        member = db.get(m.Member, (classroom.id, actor.id))
        if member is None or member.status != "active":
            fail(409, "invite_inactive")
        return classroom_dto(classroom, db.get(User, classroom.owner_id).full_name)
    if (
        classroom.owner_id == actor.id
        or classroom.status != "active"
        or invite_status(invite, at) != "pending"
    ):
        fail(409, "invite_inactive")
    member = db.get(m.Member, (classroom.id, actor.id))
    if member is None:
        db.add(
            m.Member(
                classroom_id=classroom.id,
                student_id=actor.id,
                status="active",
                joined_at=at,
            )
        )
    elif member.status != "active":
        member.status = "active"
        member.joined_at = at
    invite.status = "accepted"
    invite.accepted_by_user_id = actor.id
    invite.responded_at = at
    result = classroom_dto(classroom, db.get(User, classroom.owner_id).full_name)
    db.commit()
    return result


@router.post("/me/classroom-invitations/{invitation_id}/decline")
def decline_invite(invitation_id: UUID, actor: Student, db: Database):
    classroom, invite = locked_invite(db, actor, invitation_id)
    at = now()
    if invite.status != "declined":
        if classroom.status != "active" or invite_status(invite, at) != "pending":
            fail(409, "invite_inactive")
        invite.status = "declined"
        invite.responded_at = at
    result = student_invite(
        invite, classroom, db.get(User, classroom.owner_id).full_name, at
    )
    db.commit()
    return result
