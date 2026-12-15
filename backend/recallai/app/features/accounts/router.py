from dataclasses import dataclass
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.database.session import get_db_session
from app.features.accounts.schemas import (
    AuthSession,
    EmailRequest,
    GoogleLoginRequest,
    LoginRequest,
    RecoveryCodeRequest,
    RegisterRequest,
    RegisterResult,
    ResetPasswordRequest,
    WorkspaceSelection,
)
from app.features.accounts.service import create_session, select_workspace
from app.integrations.supabase_auth import AuthProviderError, SupabaseAuth

router = APIRouter(prefix="/auth", tags=["auth"])


def get_auth(request: Request) -> SupabaseAuth:
    auth = getattr(request.app.state, "supabase_auth", None)
    if auth is None:
        raise HTTPException(status_code=503, detail="auth_unavailable")
    return auth


Auth = Annotated[SupabaseAuth, Depends(get_auth)]
Database = Annotated[Session, Depends(get_db_session)]
Bearer = Annotated[HTTPAuthorizationCredentials | None, Depends(HTTPBearer(auto_error=False))]


def google_client_id(request: Request, auth: Auth) -> str:
    client_id = request.app.state.google_web_client_id
    if not client_id:
        raise HTTPException(status_code=503, detail="google_not_configured")
    return client_id


GoogleClientId = Annotated[str, Depends(google_client_id)]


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


@dataclass(frozen=True)
class VerifiedIdentity:
    user_id: UUID
    verified_email: str | None


def get_verified_identity(credentials: Bearer, auth: Auth) -> VerifiedIdentity:
    if credentials is None:
        raise HTTPException(status_code=401, detail="invalid_session")
    try:
        user = auth.request("GET", "user", access_token=credentials.credentials)
    except AuthProviderError as error:
        if error.status in {401, 403}:
            raise HTTPException(status_code=401, detail="invalid_session") from None
        raise auth_error(error, "invalid_session") from None
    try:
        user_id = UUID(user["id"])
    except (KeyError, TypeError, ValueError, AttributeError):
        raise HTTPException(status_code=502, detail="invalid_auth_response") from None
    email = user.get("email")
    email_confirmed_at = user.get("email_confirmed_at")
    verified_email = (
        email.strip().lower()
        if isinstance(email, str) and isinstance(email_confirmed_at, str) and email_confirmed_at
        else None
    )
    return VerifiedIdentity(user_id, verified_email)


Identity = Annotated[VerifiedIdentity, Depends(get_verified_identity)]


def verified_user_id(identity: Identity) -> UUID:
    return identity.user_id


VerifiedUser = Annotated[UUID, Depends(verified_user_id)]


@router.post("/workspace")
def choose_workspace(
    body: WorkspaceSelection, user_id: VerifiedUser, db: Database, response: Response
) -> WorkspaceSelection:
    response.headers["Cache-Control"] = "no-store"
    return select_workspace(db, user_id, body.workspace)


@router.get("/google/config")
def google_config(client_id: GoogleClientId) -> dict[str, str]:
    return {"web_client_id": client_id}


@router.post("/google", dependencies=[Depends(google_client_id)])
def google_login(
    body: GoogleLoginRequest,
    auth: Auth,
    db: Database,
    response: Response,
) -> AuthSession:
    try:
        # Supabase verifies the Google token and nonce before we write a profile.
        payload = auth.request(
            "POST",
            "token?grant_type=id_token",
            data={
                "provider": "google",
                "id_token": body.id_token.get_secret_value(),
                "nonce": body.nonce.get_secret_value(),
            },
        )
    except AuthProviderError as error:
        if error.code in {"provider_disabled", "provider_not_enabled", "oauth_provider_not_supported"}:
            raise HTTPException(status_code=503, detail="google_not_configured") from None
        raise auth_error(error, "google_sign_in_failed") from None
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
