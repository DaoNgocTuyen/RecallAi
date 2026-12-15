from fastapi import APIRouter

from app.features.classrooms.assignments import router as assignments_router
from app.features.classrooms.classes import router as classes_router
from app.features.classrooms.dashboard import router as dashboard_router
from app.features.classrooms.exams import router as exams_router
from app.features.classrooms.flashcard_generation import router as generation_router
from app.features.classrooms.flashcards import router as flashcards_router
from app.features.classrooms.member_insights import router as member_insights_router
from app.features.classrooms.results import router as results_router

router = APIRouter()
router.include_router(classes_router)
router.include_router(dashboard_router)
router.include_router(exams_router)
router.include_router(assignments_router)
router.include_router(results_router)
router.include_router(member_insights_router)
router.include_router(generation_router)
router.include_router(flashcards_router)
