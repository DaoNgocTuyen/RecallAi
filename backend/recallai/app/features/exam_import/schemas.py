from typing import Literal

from pydantic import BaseModel, Field


class ContentBlock(BaseModel):
    type: Literal["text", "math", "image", "table"]
    text: str = ""
    data: str = ""
    alt: str = ""
    rows: list[list[str]] = Field(default_factory=list)


class ExamChoice(BaseModel):
    id: str
    blocks: list[ContentBlock]


class ImportedQuestion(BaseModel):
    id: str
    number: int
    page: int
    blocks: list[ContentBlock]
    choices: list[ExamChoice]
    correct_choice_id: str | None = None
    answer_source: Literal["none", "printed_key"] = "none"
    warnings: list[str] = Field(default_factory=list)


class ImportedExam(BaseModel):
    schema_version: Literal[1] = 1
    title: str
    source_name: str
    engine: Literal["datalab"] = "datalab"
    questions: list[ImportedQuestion]
    warnings: list[str] = Field(default_factory=list)
