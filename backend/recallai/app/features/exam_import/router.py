"""Local prototype HTTP boundary; extracted documents stay in the response only."""

import asyncio
import io
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, File, HTTPException, Request, Response, UploadFile
from PIL import Image, UnidentifiedImageError

from app.features.exam_import.geometry.router import router as geometry_router
from app.features.exam_import.parser import parse_exam
from app.features.exam_import.provider import ImportFailure, convert_document
from app.features.exam_import.schemas import ImportedExam

router = APIRouter(prefix="/exam-import", tags=["exam-import"])
router.include_router(geometry_router)
MAX_BYTES = 25 * 1024 * 1024
MIME = {
    "pdf": "application/pdf",
    "png": "image/png",
    "jpg": "image/jpeg",
    "jpeg": "image/jpeg",
    "webp": "image/webp",
}


def validate_file(content: bytes, extension: str):
    if extension not in MIME:
        raise ImportFailure("unsupported_file", 415)
    if not content:
        raise ImportFailure("empty_file", 400)
    if extension == "pdf":
        if not content.startswith(b"%PDF-"):
            raise ImportFailure("invalid_file", 415)
        return
    try:
        with Image.open(io.BytesIO(content)) as image:
            if image.width * image.height > 20_000_000:
                raise ImportFailure("image_too_large", 413)
            if Image.MIME.get(image.format) != MIME[extension]:
                raise ImportFailure("invalid_file", 415)
            image.verify()
    # Pillow's PNG checksum verifier raises SyntaxError for damaged IDAT chunks.
    except (UnidentifiedImageError, OSError, SyntaxError, Image.DecompressionBombError):
        raise ImportFailure("invalid_file", 415) from None


@router.get("/status")
def import_status(request: Request):
    settings = request.app.state.settings
    return {
        "configured": bool(settings.datalab_api_key),
        "engine": "datalab",
        "max_bytes": MAX_BYTES,
        "max_pages": settings.datalab_max_pages,
        "geometry_configured": bool(settings.geometry_api_key),
    }


@router.post("/extract", response_model=ImportedExam)
async def extract_exam(
    request: Request, response: Response, file: Annotated[UploadFile, File()]
):
    response.headers["Cache-Control"] = "no-store"
    lock: asyncio.Lock = request.app.state.exam_import_lock
    try:
        if lock.locked():
            raise ImportFailure("import_busy", 429)
        async with lock:
            content = await file.read(MAX_BYTES + 1)
            if len(content) > MAX_BYTES:
                raise ImportFailure("file_too_large", 413)
            source_name = Path((file.filename or "exam").replace("\\", "/")).name[:200]
            extension = source_name.rsplit(".", 1)[-1].lower()
            await asyncio.to_thread(validate_file, content, extension)
            settings = request.app.state.settings
            result = await convert_document(
                content, extension, MIME[extension], settings
            )
            exam = await asyncio.to_thread(
                parse_exam, result, source_name, settings.datalab_max_pages
            )
            if not exam.questions:
                raise ImportFailure("no_questions")
            return exam
    except ImportFailure as error:
        raise HTTPException(status_code=error.status, detail=error.code) from None
    finally:
        await file.close()
