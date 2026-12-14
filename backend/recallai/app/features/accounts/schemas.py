from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, EmailStr, Field, SecretStr, StringConstraints

NewPassword = Annotated[SecretStr, Field(min_length=6, max_length=128)]
Workspace = Literal["student", "teacher"]


class EmailRequest(BaseModel):
    email: EmailStr


class LoginRequest(EmailRequest):
    password: SecretStr = Field(min_length=1, max_length=128)


class GoogleLoginRequest(BaseModel):
    id_token: SecretStr = Field(min_length=1, max_length=8192)
    nonce: SecretStr = Field(min_length=64, max_length=64)


class RegisterRequest(EmailRequest):
    full_name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
    password: NewPassword


class RecoveryCodeRequest(EmailRequest):
    code: SecretStr = Field(min_length=6, max_length=10)


class ResetPasswordRequest(BaseModel):
    recovery_token: SecretStr = Field(min_length=1, max_length=8192)
    password: NewPassword


class AuthSession(BaseModel):
    access_token: str
    user_id: UUID
    email: EmailStr
    full_name: str
    workspace: Workspace | None = None


class WorkspaceSelection(BaseModel):
    workspace: Workspace


class RegisterResult(BaseModel):
    session: AuthSession | None = None
