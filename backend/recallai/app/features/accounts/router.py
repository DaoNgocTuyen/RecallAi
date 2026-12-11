from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy.orm import Session

from app.database.session import get_db_session
from app.features.accounts.schemas import (
    AuthSession,
    EmailRequest,
    LoginRequest,
    RecoveryCodeRequest,
    RegisterRequest,
    RegisterResult,
    ResetPasswordRequest,
)
from app.features.accounts.service import create_session
from app.integrations.supabase_auth import AuthProviderError, SupabaseAuth

router = APIRouter(prefix="/auth", tags=["auth"])


def get_auth(request: Request) -> SupabaseAuth:
    auth = getattr(request.app.state, "supabase_auth", None)
    if auth is None:
        raise HTTPException(status_code=503, detail="auth_unavailable")
    return auth


Auth = Annotated[SupabaseAuth, Depends(get_auth)]
Database = Annotated[Session, Depends(get_db_session)]


def auth_error(error: AuthProviderError, fallback: str) -> HTTPException:
    if error.status == 429:
        return HTTPException(status_code=429, detail="auth_rate_limited")
    if error.status >= 500 or error.code == "email_address_not_authorized":
        return HTTPException(status_code=503, detail="auth_unavailable")
    if error.code == "weak_password":
        return HTTPException(status_code=400, detail="weak_password")
    return HTTPException(status_code=400, detail=fallback)


@router.post("/login")
def login(body: LoginRequest, auth: Auth, db: Database, response: Response) -> AuthSession:
    try:
        payload = auth.request(
            "POST", "token?grant_type=password",
            data={"email": body.email, "password": body.password.get_secret_value()},
        )
    except AuthProviderError as error:
        if error.code == "invalid_credentials":
            raise HTTPException(status_code=401, detail="invalid_credentials") from None
        if error.code == "email_not_confirmed":
            raise HTTPException(status_code=403, detail="email_not_confirmed") from None
        raise auth_error(error, "invalid_credentials") from None
    response.headers["Cache-Control"] = "no-store"
    return create_session(payload, db)


@router.post("/register")
def register(body: RegisterRequest, auth: Auth, db: Database, response: Response) -> RegisterResult:
    try:
        payload = auth.request(
            "POST", "signup",
            data={
                "email": body.email,
                "password": body.password.get_secret_value(),
                "data": {"full_name": body.full_name},
            },
        )
    except AuthProviderError as error:
        if error.code in {"user_already_exists", "email_exists"}:
            return RegisterResult()
        raise auth_error(error, "registration_failed") from None

    # Confirm-email projects only issue a session after the confirmation step.
    response.headers["Cache-Control"] = "no-store"
    if not payload.get("access_token"):
        return RegisterResult()
    return RegisterResult(session=create_session(payload, db))


@router.post("/forgot-password", status_code=202)
def forgot_password(body: EmailRequest, auth: Auth) -> None:
    try:
        auth.request("POST", "recover", data={"email": body.email})
    except AuthProviderError as error:
        # Returning the same result avoids exposing whether the address is registered.
        if error.code not in {"user_not_found", "email_address_not_authorized"}:
            raise auth_error(error, "recovery_failed") from None


@router.post("/verify-recovery")
def verify_recovery(body: RecoveryCodeRequest, auth: Auth, response: Response) -> dict[str, str]:
    try:
        payload = auth.request(
            "POST", "verify",
            data={"email": body.email, "token": body.code.get_secret_value(), "type": "recovery"},
        )
    except AuthProviderError as error:
        raise auth_error(error, "invalid_recovery_code") from None

    # Keep the recovery token separate from the app's regular login session.
    token = payload.get("access_token")
    if not isinstance(token, str) or not token:
        raise HTTPException(status_code=502, detail="invalid_auth_response")
    response.headers["Cache-Control"] = "no-store"
    return {"recovery_token": token}


@router.post("/reset-password", status_code=204)
def reset_password(body: ResetPasswordRequest, auth: Auth) -> None:
    try:
        auth.request(
            "PUT", "user",
            access_token=body.recovery_token.get_secret_value(),
            data={"password": body.password.get_secret_value()},
        )
    except AuthProviderError as error:
        if error.code == "same_password":
            raise HTTPException(status_code=400, detail="same_password") from None
        raise auth_error(error, "password_reset_failed") from None
