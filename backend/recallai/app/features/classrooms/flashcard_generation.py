"""Private flashcard preview: read one source, generate once, persist nothing."""

import asyncio
import math
import re
import time
from contextlib import contextmanager
from pathlib import PurePath
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from pydantic import BaseModel

from app.features.accounts.router import Database
from app.features.classrooms.common import PrivateRoute, Student, fail
from app.features.classrooms.schemas import CardWrite
from app.features.exam_import.content import IMAGE, clean_text
from app.features.exam_import.provider import ImportFailure, convert_document
from app.features.exam_import.router import MIME, validate_file
from app.integrations.groq_flashcards import (
    GroqLimit,
    excerpt,
    generate_cards,
    groq_key,
)

MAX_BYTES = 10 * 1024 * 1024
MAX_TEXT_CHARS = 100_000
MAX_PAGES = 6


class Preview(BaseModel):
    cards: list[CardWrite]
    source_truncated: bool


class UploadRoute(PrivateRoute):
    def get_route_handler(self):
        route = super().get_route_handler()

        async def bounded(request: Request):
            # Limit the multipart stream before even a chunked upload can spool to disk.
            remaining = MAX_BYTES + 64 * 1024

            async def receive():
                nonlocal remaining
                message = await request.receive()
                remaining -= len(message.get("body", b""))
                if remaining < 0:
                    fail(413, "file_too_large")
                return message

            return await route(Request(request.scope, receive))

        return bounded


router = APIRouter(
    prefix="/me/flashcard-decks", tags=["flashcards"], route_class=UploadRoute
)


class GenerationGate:
    """Single event loop per worker; no account data or material cached."""

    def __init__(self):
        self.active: set[UUID] = set()
        self.cooldowns: dict[UUID, float] = {}

    @contextmanager
    def slot(self, student_id: UUID):
        now = time.monotonic()
        self.cooldowns = {k: v for k, v in self.cooldowns.items() if v > now}
        if len(self.active) >= 2 or student_id in self.active:
            fail(429, "generation_busy")
        if student_id in self.cooldowns:
            wait = math.ceil(self.cooldowns[student_id] - now)
            raise HTTPException(
                429, "generation_busy", headers={"Retry-After": str(wait)}
            )
        self.active.add(student_id)
        try:
            yield
        finally:
            self.active.remove(student_id)

    def cooldown(self, student_id: UUID, seconds: int = 5):
        self.cooldowns[student_id] = time.monotonic() + seconds


def preview_student(actor: Student, db: Database) -> UUID:
    # Release the read-only DB transaction before waiting for OCR or generation.
    student_id = actor.id
    db.rollback()
    return student_id


def txt_content(content: bytes) -> tuple[str, bool]:
    try:
        source = content.decode("utf-8-sig")
    except UnicodeDecodeError:
        raise ImportFailure("invalid_file", 415) from None
    if "\x00" in source or source.startswith("%PDF-"):
        raise ImportFailure("invalid_file", 415)
    return source[:MAX_TEXT_CHARS], len(source) > MAX_TEXT_CHARS


def ocr_content(result: dict, page_cap: int) -> tuple[str, bool]:
    source = result.get("markdown") or ""
    if not isinstance(source, str):
        raise ImportFailure("datalab_invalid_response", 502)
    pages = result.get("page_count")
    shortened = len(source) > MAX_TEXT_CHARS or (
        isinstance(pages, int) and pages >= page_cap
    )
    # Drop embedded OCR images, file references and page markers before Groq.
    source = re.sub(IMAGE, "", source[:MAX_TEXT_CHARS])
    return clean_text(source), shortened


async def material(file: UploadFile, request: Request) -> tuple[str, bool]:
    ext = PurePath(file.filename or "").suffix.lower().lstrip(".")
    if ext not in {*MIME, "txt"}:
        raise ImportFailure("unsupported_file", 415)
    content = await file.read(MAX_BYTES + 1)
    if not content:
        raise ImportFailure("empty_file", 400)
    if len(content) > MAX_BYTES:
        raise ImportFailure("file_too_large", 413)
    if ext == "txt":
        return await asyncio.to_thread(txt_content, content)
    await asyncio.to_thread(validate_file, content, ext)
    lock = request.app.state.exam_import_lock
    if lock.locked():
        raise ImportFailure("import_busy", 429)
    settings = request.app.state.settings
    cap = min(settings.datalab_max_pages, MAX_PAGES)
    async with lock:
        result = await convert_document(
            content,
            ext,
            MIME[ext],
            settings.model_copy(update={"datalab_max_pages": cap}),
        )
    return await asyncio.to_thread(ocr_content, result, cap)


@router.post("/generate")
async def preview(
    request: Request,
    student_id: Annotated[UUID, Depends(preview_student)],
    count: Annotated[str, Form(pattern=r"^([1-9]|10)$")],
    description: Annotated[str, Form(max_length=1000)] = "",
    file: Annotated[UploadFile | None, File()] = None,
) -> Preview:
    description = description.strip()
    if not description and file is None:
        fail(422, "missing_material")
    gate: GenerationGate = request.app.state.flashcard_gate
    try:
        key = groq_key(request.app.state.settings)
        with gate.slot(student_id):
            source, clipped = "", False
            if file is not None:
                source, clipped = await material(file, request)
                if not any(ch.isalnum() for ch in source):
                    fail(422, "no_text")
            source, truncated = excerpt(source.strip(), description)
            try:
                cards = await generate_cards(description, source, int(count), key)
            finally:
                gate.cooldown(student_id)
            return Preview(cards=cards, source_truncated=clipped or truncated)
    except ImportFailure as error:
        headers = None
        if error.status == 429 and error.code != "import_busy":
            wait = error.retry_after if isinstance(error, GroqLimit) else 30
            gate.cooldown(student_id, wait)
            headers = {"Retry-After": str(wait)}
        raise HTTPException(error.status, error.code, headers=headers) from None
