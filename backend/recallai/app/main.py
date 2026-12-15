import asyncio
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI, Request
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy.orm import sessionmaker

from app.api.v1.router import router
from app.core.config import Settings
from app.database.session import create_db_engine
from app.features.classrooms.flashcard_generation import GenerationGate
from app.integrations.supabase_auth import SupabaseAuth


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings if settings is not None else Settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        app.state.settings = settings
        app.state.exam_import_lock = asyncio.Lock()
        app.state.flashcard_gate = GenerationGate()
        engine = (
            create_db_engine(settings.database_url)
            if settings.database_url is not None
            else None
        )
        app.state.db_session_factory = (
            sessionmaker(bind=engine) if engine is not None else None
        )
        try:
            app.state.supabase_auth = None
            if settings.supabase_url and settings.supabase_publishable_key:
                base_url = str(settings.supabase_url).rstrip("/") + "/auth/v1/"
                headers = {"apikey": settings.supabase_publishable_key.get_secret_value()}
                with httpx.Client(base_url=base_url, headers=headers, timeout=10) as client:
                    app.state.supabase_auth = SupabaseAuth(client)
                    yield
            else:
                yield
        finally:
            if engine is not None:
                engine.dispose()

    app = FastAPI(title="RecallAI API", version="0.1.0", lifespan=lifespan)
    app.state.google_web_client_id = settings.google_web_client_id

    @app.exception_handler(RequestValidationError)
    async def validation_error(request: Request, error: RequestValidationError):
        # FastAPI includes rejected input by default. Auth requests can contain secrets.
        if request.url.path.startswith("/api/v1/auth/"):
            return JSONResponse(status_code=422, content={"detail": "invalid_auth_input"})
        return await request_validation_exception_handler(request, error)

    if settings.cors_origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=settings.cors_origins,
            allow_methods=["GET", "POST", "PUT", "DELETE"],
            allow_headers=["Authorization", "Content-Type"],
        )

    app.include_router(router, prefix="/api/v1")
    return app


app = create_app()
