from typing import Literal

from pydantic import BaseModel, Field, model_validator

from app.features.exam_import.content import image_block
from app.features.exam_import.geometry.renderer import render_svg
from app.features.exam_import.geometry.schemas import GeometrySpec


class Block(BaseModel):
    type: Literal["text", "math", "image", "table"]
    text: str = Field(default="", max_length=30000)
    data: str = Field(default="", max_length=16_000_100)
    alt: str = Field(default="", max_length=2000)
    rows: list[list[str]] = Field(default_factory=list, max_length=500)
    geometry: GeometrySpec | None = None
    use_rebuilt: bool = False
    geometry_warnings: list[str] = Field(default_factory=list, max_length=30)
    rebuilt_svg: str = ""

    @model_validator(mode="after")
    def validate_content(self):
        self.rebuilt_svg = ""
        if self.type in ("text", "math") and not self.text.strip():
            raise ValueError("Empty text")
        if self.type == "table" and not any(
            cell.strip() for row in self.rows for cell in row
        ):
            raise ValueError("Empty table")
        if self.type == "image":
            encoded = self.data.partition(",")[2]
            original = image_block("figure", {"figure": encoded}, self.alt)
            if not original or original.data != self.data:
                raise ValueError("Invalid image")
            if self.geometry:
                self.rebuilt_svg = render_svg(self.geometry)
            elif self.use_rebuilt:
                raise ValueError("Missing geometry")
        elif self.data or self.use_rebuilt or self.geometry:
            raise ValueError("Unexpected image data")
        return self


class Choice(BaseModel):
    id: Literal["A", "B", "C", "D", "E", "F"]
    blocks: list[Block] = Field(min_length=1, max_length=100)


class Question(BaseModel):
    number: int = Field(default=1, ge=0)
    page: int = Field(default=1, ge=0)
    blocks: list[Block] = Field(min_length=1, max_length=100)
    choices: list[Choice] = Field(min_length=2, max_length=6)
    correct_choice_id: str | None = None
    answer_source: Literal["none", "printed_key", "user_confirmed"] = "none"
    warnings: list[str] = Field(default_factory=list, max_length=100)

    @model_validator(mode="after")
    def validate_choices(self):
        ids = [c.id for c in self.choices]
        if ids != list("ABCDEF"[: len(ids)]):
            raise ValueError("Choices must be sequential")
        if self.correct_choice_id is not None and self.correct_choice_id not in ids:
            raise ValueError("Invalid answer")
        if self.correct_choice_id is None:
            self.answer_source = "none"
        elif self.answer_source == "none":
            self.answer_source = "user_confirmed"
        return self


class Entry(BaseModel):
    source: str = Field(default="Tự soạn", min_length=1, max_length=250)
    topic: str = Field(default="", max_length=120)
    question: Question


class Batch(BaseModel):
    items: list[Entry] = Field(min_length=1, max_length=200)
