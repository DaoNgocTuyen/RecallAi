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
    datalab_api_key: SecretStr | None = None
    datalab_mode: str = "accurate"
    datalab_max_pages: int = Field(default=6, ge=1, le=50)
    datalab_timeout_seconds: int = Field(default=240, ge=10, le=600)
    groq_api_key: SecretStr | None = None
    geometry_api_key: SecretStr | None = None
    geometry_model: str = "qwen/qwen3.8-27b"
