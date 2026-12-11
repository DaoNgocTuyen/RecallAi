from typing import Any
from uuid import UUID

from fastapi import HTTPException
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from app.features.accounts.models import User
from app.features.accounts.schemas import AuthSession


def create_session(payload: dict[str, Any], db: Session) -> AuthSession:
    user = payload.get("user")
    if not isinstance(user, dict) or not payload.get("access_token"):
        raise HTTPException(status_code=502, detail="invalid_auth_response")
    try:
        user_id = UUID(user["id"])
        email = user["email"]
        if not isinstance(email, str) or "@" not in email:
            raise ValueError("Missing user email.")
    except (KeyError, TypeError, ValueError, AttributeError):
        raise HTTPException(status_code=502, detail="invalid_auth_response") from None

    # Use the identity returned by Supabase; signup metadata only supplies a display name.
    metadata = user.get("user_metadata")
    raw_name = metadata.get("full_name") if isinstance(metadata, dict) else None
    full_name = raw_name.strip()[:120] if isinstance(raw_name, str) else ""
    if not full_name:
        full_name = email.split("@", 1)[0][:120]

    # Repeated logins and concurrent requests must preserve an existing profile.
    db.execute(
        insert(User)
        .values(id=user_id, full_name=full_name)
        .on_conflict_do_nothing(index_elements=[User.id])
    )
    profile = db.get(User, user_id)
    if profile is None:
        raise HTTPException(status_code=502, detail="profile_unavailable")
    session = AuthSession(
        access_token=payload["access_token"],
        user_id=user_id,
        email=email,
        full_name=profile.full_name,
    )
    db.commit()
    return session
