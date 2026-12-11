from pydantic import Field, HttpUrl, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="RECALLAI_", env_file=".env")

    cors_origins: list[str] = Field(default_factory=list)
    database_url: SecretStr | None = None
    supabase_url: HttpUrl | None = None
    supabase_publishable_key: SecretStr | None = None
    google_web_client_id: str | None = Field(
        default=None, pattern=r"^[A-Za-z0-9_-]+\.apps\.googleusercontent\.com$"
    )
