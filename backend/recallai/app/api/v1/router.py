from fastapi import APIRouter

from app.api.v1.health import router as health_router
from app.features.accounts.router import router as auth_router
from app.features.classrooms.router import router as classroom_router
from app.features.exam_import.router import router as exam_import_router
from app.features.question_bank.router import router as bank_router

router = APIRouter()
router.include_router(health_router)
router.include_router(auth_router)
router.include_router(exam_import_router)
router.include_router(bank_router)
router.include_router(classroom_router)
