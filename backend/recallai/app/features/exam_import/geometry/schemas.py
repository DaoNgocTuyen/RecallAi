from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

Coordinate = float


class Point(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)
    id: str = Field(pattern=r"^[A-Za-z][A-Za-z0-9_'′]{0,24}$")
    x: float = Field(ge=0, le=1000)
    y: float = Field(ge=0, le=1000)


class Segment(BaseModel):
    model_config = ConfigDict(extra="forbid")
    start: str
    end: str
    dashed: bool = False
    arrow_start: bool = False
    arrow_end: bool = False


class Ellipse(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)
    center: str
    rx: float = Field(gt=0, le=450)
    ry: float = Field(gt=0, le=450)
    upper_dashed: bool = False
    lower_dashed: bool = False


class Label(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)
    point: str
    text: str = Field(min_length=1, max_length=40)
    dx: float = Field(default=0, ge=-500, le=500)
    dy: float = Field(default=-15, ge=-500, le=500)


class Construction(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)
    kind: Literal["midpoint", "projection", "intersection", "along"]
    target: str
    a: str
    b: str
    c: str | None = None
    d: str | None = None
    ratio: float = Field(default=0.5, ge=0, le=1)


class GeometrySpec(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)
    description: str = Field(min_length=1, max_length=500)
    points: list[Point] = Field(min_length=2, max_length=100)
    segments: list[Segment] = Field(default_factory=list, max_length=160)
    ellipses: list[Ellipse] = Field(default_factory=list, max_length=30)
    labels: list[Label] = Field(default_factory=list, max_length=100)
    constructions: list[Construction] = Field(default_factory=list, max_length=60)

    @model_validator(mode="after")
    def references_exist(self):
        ids = {p.id for p in self.points}
        if len(ids) != len(self.points):
            raise ValueError("Point identifiers must be unique.")
        references = [r for s in self.segments for r in (s.start, s.end)]
        references += [e.center for e in self.ellipses] + [
            label.point for label in self.labels
        ]
        for construction in self.constructions:
            references.extend([construction.target, construction.a, construction.b])
            references.extend(
                r for r in (construction.c, construction.d) if r is not None
            )
            if construction.kind == "projection" and construction.c is None:
                raise ValueError("Projection requires c (point to project).")
            if construction.kind == "intersection" and (
                construction.c is None or construction.d is None
            ):
                raise ValueError("Intersection requires c and d.")
            if construction.target in {
                construction.a,
                construction.b,
                construction.c,
                construction.d,
            }:
                raise ValueError("A construction cannot depend on its own target.")
        if any(reference not in ids for reference in references):
            raise ValueError("A drawing references an unknown point.")
        if not self.segments and not self.ellipses:
            raise ValueError("Drawing must contain lines or ellipses.")
        return self


class RebuildRequest(BaseModel):
    image: str = Field(max_length=12_000_000)
    context: str = Field(default="", max_length=8000)


class RebuildResult(BaseModel):
    spec: GeometrySpec
    svg: str
    provider: str = "groq"
    warnings: list[str] = Field(
        default_factory=lambda: [
            "Bản dựng là đề xuất. Kiểm tra nhãn, nét khuất và quan hệ hình học với ảnh gốc trước khi sử dụng."
        ]
    )
