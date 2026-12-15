import re
from datetime import UTC
from typing import Annotated, Literal
from uuid import UUID

from pydantic import (
    AwareDatetime,
    BaseModel,
    ConfigDict,
    Field,
    StringConstraints,
    field_validator,
    model_validator,
)

from app.features.question_bank.schemas import Question

Name = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=160)
]
Title = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)
]
Side = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=5000)
]
ChoiceId = Literal["A", "B", "C", "D", "E", "F"]
GMAIL = re.compile(r"[a-z0-9][a-z0-9.+]{0,63}@gmail\.com")


def normalize_gmail(value):
    email = value.strip().lower()
    if not GMAIL.fullmatch(email) or ".." in email or ".@" in email:
        raise ValueError("Use a Gmail address.")
    return email


class Write(BaseModel):
    model_config = ConfigDict(extra="forbid")


class ClassroomWrite(Write):
    name: Name
    description: str = Field(default="", max_length=2000)


class InviteWrite(Write):
    email: str = Field(max_length=254)

    @field_validator("email")
    @classmethod
    def validate_email(cls, value):
        return normalize_gmail(value)


class ChapterWrite(Write):
    name: Name


class ItemWrite(Question):
    id: UUID | None = None
    chapter_id: UUID | None = None
    source_name: str | None = Field(default=None, max_length=250)
    page: int | None = Field(default=None, ge=0)


class ExamWrite(Write):
    title: Title
    chapter_id: UUID
    items: list[ItemWrite] = Field(min_length=1, max_length=200)

    @model_validator(mode="after")
    def unique_ids(self):
        ids = [row.id for row in self.items if row.id]
        if len(ids) != len(set(ids)):
            raise ValueError("Repeated exam item.")
        return self


class ExamUpdate(ExamWrite):
    expected_revision: int = Field(ge=1)


class AssignmentWrite(Write):
    exam_id: UUID
    exam_revision: int = Field(ge=1)
    exam_item_ids: list[UUID] | None = Field(default=None, min_length=1, max_length=200)
    title: Title
    kind: Literal["homework", "quiz"]
    opens_at: AwareDatetime | None = None
    due_at: AwareDatetime
    attempt_limit: Literal[1] = 1
    answer_visibility: Literal["never", "after_close_and_publish"] = "never"
    publish_key: UUID

    @model_validator(mode="after")
    def validate_items_and_dates(self):
        if self.exam_item_ids and len(self.exam_item_ids) != len(
            set(self.exam_item_ids)
        ):
            raise ValueError("Repeated exam item.")
        if self.opens_at is not None:
            self.opens_at = self.opens_at.astimezone(UTC)
        self.due_at = self.due_at.astimezone(UTC)
        return self


class AnswerWrite(Write):
    item_id: UUID
    choice_id: ChoiceId


class AnswersWrite(Write):
    expected_revision: int = Field(ge=0)
    answers: list[AnswerWrite] = Field(max_length=200)

    @model_validator(mode="after")
    def validate_unique_answers(self):
        if len({row.item_id for row in self.answers}) != len(self.answers):
            raise ValueError("Repeated assignment item.")
        return self


class FeedbackWrite(Write):
    feedback_text: str = Field(max_length=2000)


class DeckWrite(Write):
    name: Name


class CardWrite(Write):
    front: Side
    back: Side


class DeckCreate(DeckWrite):
    cards: list[CardWrite] | None = Field(default=None, min_length=1, max_length=10)
    client_request_id: UUID | None = None

    @model_validator(mode="after")
    def require_id_for_batch(self):
        if (self.cards is None) != (self.client_request_id is None):
            raise ValueError("Provide cards and client_request_id together.")
        return self
