from fastapi import APIRouter, HTTPException, Request, Response

from app.features.exam_import.geometry.renderer import render_svg
from app.features.exam_import.geometry.schemas import (
    GeometrySpec,
    RebuildRequest,
    RebuildResult,
)
from app.features.exam_import.geometry.service import rebuild_geometry
from app.features.exam_import.provider import ImportFailure

router = APIRouter(prefix="/geometry", tags=["exam-geometry"])


@router.post("/rebuild", response_model=RebuildResult)
async def rebuild(body: RebuildRequest, request: Request, response: Response):
    response.headers["Cache-Control"] = "no-store"
    try:
        lock = request.app.state.exam_import_lock
        if lock.locked():
            raise ImportFailure("import_busy", 429)
        async with lock:
            return await rebuild_geometry(body, request.app.state.settings)
    except ImportFailure as error:
        raise HTTPException(status_code=error.status, detail=error.code) from None


@router.post("/render", response_model=RebuildResult)
def render(spec: GeometrySpec, response: Response):
    response.headers["Cache-Control"] = "no-store"
    try:
        return RebuildResult(spec=spec, svg=render_svg(spec), provider="manual")
    except ValueError:
        raise HTTPException(status_code=422, detail="geometry_invalid_result") from None
