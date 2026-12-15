"""Rank study topics using validated counts from the classroom grading service.

Callers are responsible for authorization and visibility. Teachers receive only
their assignment's submitted evidence. Students receive only their own published
chapter aggregates, with at most the latest published attempt per assignment.
This module does not receive student identifiers, question text or answer keys.
"""

from dataclasses import dataclass
from fractions import Fraction
from typing import Literal

_MIN_CHAPTER_OPPORTUNITIES = 3
_MIN_TEACHER_SUBMISSIONS = 2
_REVIEW_THRESHOLD = Fraction(3, 5)


def _nonnegative_int(name: str, value: int) -> None:
    if type(value) is not int or value < 0:
        raise ValueError(f"{name} must be a nonnegative integer")


def _required_text(name: str, value: str) -> None:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{name} must be nonempty text")


@dataclass(frozen=True, slots=True)
class OutcomeCounts:
    correct_count: int
    wrong_count: int
    unanswered_count: int

    def __post_init__(self) -> None:
        for name in ("correct_count", "wrong_count", "unanswered_count"):
            _nonnegative_int(name, getattr(self, name))

    @property
    def opportunity_count(self) -> int:
        """One keyed item in one graded submission; blanks still count."""
        return self.correct_count + self.wrong_count + self.unanswered_count


@dataclass(frozen=True, slots=True)
class ChapterEvidence:
    chapter_id: str
    label: str
    counts: OutcomeCounts

    def __post_init__(self) -> None:
        _required_text("chapter_id", self.chapter_id)
        _required_text("label", self.label)


@dataclass(frozen=True, slots=True)
class ItemEvidence:
    item_id: str
    position: int
    chapter_id: str
    counts: OutcomeCounts

    def __post_init__(self) -> None:
        _required_text("item_id", self.item_id)
        _required_text("chapter_id", self.chapter_id)
        _nonnegative_int("position", self.position)
        if not self.position:
            raise ValueError("position must start at 1")


@dataclass(frozen=True, slots=True)
class AggregateEvidence:
    role: Literal["teacher", "student"]
    chapters: tuple[ChapterEvidence, ...] = ()
    items: tuple[ItemEvidence, ...] = ()
    recipient_count: int = 0
    submitted_count: int = 0


@dataclass(frozen=True, slots=True)
class ChapterGuidance:
    chapter_id: str
    label: str
    opportunity_count: int
    correct_count: int
    wrong_count: int
    unanswered_count: int
    enough_data: bool
    needs_review: bool
    accuracy: float | None
    reason: str
    study_action: str | None
    suggested_item_ids: tuple[str, ...]


@dataclass(frozen=True, slots=True)
class Guidance:
    enough_data: bool
    chapters: tuple[ChapterGuidance, ...]
    suggested_item_ids: tuple[str, ...]


def _validate(evidence: AggregateEvidence) -> dict[str, list[ItemEvidence]]:
    if evidence.role not in ("teacher", "student"):
        raise ValueError("role must be teacher or student")
    _nonnegative_int("recipient_count", evidence.recipient_count)
    _nonnegative_int("submitted_count", evidence.submitted_count)
    if evidence.submitted_count > evidence.recipient_count:
        raise ValueError("submitted_count cannot exceed recipient_count")
    if evidence.role == "student" and (
        evidence.items or evidence.recipient_count or evidence.submitted_count
    ):
        raise ValueError("student guidance accepts only published chapter aggregates")

    chapters = {chapter.chapter_id: chapter.counts for chapter in evidence.chapters}
    if len(chapters) != len(evidence.chapters):
        raise ValueError("duplicate chapter_id")

    if evidence.role == "teacher":
        if evidence.submitted_count == 0 and any(
            counts.opportunity_count for counts in chapters.values()
        ):
            raise ValueError("teacher evidence requires submitted attempts")
        if evidence.submitted_count and any(
            counts.opportunity_count % evidence.submitted_count
            for counts in chapters.values()
        ):
            raise ValueError(
                "chapter opportunities must be keyed items times submissions"
            )

    items_by_chapter: dict[str, list[ItemEvidence]] = {}
    ids: set[str] = set()
    positions: set[int] = set()
    for item in evidence.items:
        if item.item_id in ids or item.position in positions:
            raise ValueError("duplicate assignment item id or position")
        ids.add(item.item_id)
        positions.add(item.position)
        if item.chapter_id not in chapters:
            raise ValueError("item has no matching chapter evidence")
        if item.counts.opportunity_count != evidence.submitted_count:
            raise ValueError("each eligible item needs an outcome for every submission")
        items_by_chapter.setdefault(item.chapter_id, []).append(item)

    # Items can be a vetted subset of the chapter, but cannot exceed its totals.
    for chapter_id, items in items_by_chapter.items():
        for name in ("correct_count", "wrong_count", "unanswered_count"):
            if sum(getattr(item.counts, name) for item in items) > getattr(
                chapters[chapter_id], name
            ):
                raise ValueError("eligible items contradict their chapter totals")
    return items_by_chapter


def _correct_rate(counts: OutcomeCounts) -> Fraction:
    return Fraction(counts.correct_count, counts.opportunity_count)


def _sort_rate(counts: OutcomeCounts) -> Fraction:
    # Lowest correct rate means highest proportion wrong or unanswered.
    return _correct_rate(counts) if counts.opportunity_count else Fraction(2)


def _display_accuracy(counts: OutcomeCounts) -> float:
    n = counts.opportunity_count
    # Exact half-up rounding for a percentage with two decimal places.
    return ((2 * counts.correct_count * 10_000 + n) // (2 * n)) / 100


def _chapter_guidance(
    chapter: ChapterEvidence,
    items: list[ItemEvidence],
    *,
    teacher_has_submissions: bool,
) -> ChapterGuidance:
    counts = chapter.counts
    n = counts.opportunity_count
    enough_data = teacher_has_submissions and n >= _MIN_CHAPTER_OPPORTUNITIES
    needs_review = enough_data and _correct_rate(counts) < _REVIEW_THRESHOLD
    reason = (
        f"Đúng {counts.correct_count}/{n} lượt chấm; "
        f"sai {counts.wrong_count}, bỏ trống {counts.unanswered_count}."
        if n
        else "Chưa có lượt chấm cho chương này."
    )
    if not teacher_has_submissions:
        reason += f" Cần ít nhất {_MIN_TEACHER_SUBMISSIONS} bài nộp để gợi ý ôn tập."
    elif not enough_data:
        reason += (
            f" Cần ít nhất {_MIN_CHAPTER_OPPORTUNITIES} lượt chấm để gợi ý ôn tập."
        )

    action = None
    suggested_item_ids: tuple[str, ...] = ()
    if needs_review:
        if counts.unanswered_count > counts.wrong_count:
            action = "Xem một ví dụ mẫu, rồi thử làm các câu tương tự và ghi lại bước còn vướng."
        else:
            action = (
                "Đối chiếu từng bước với ví dụ mẫu, rồi làm lại vài câu cùng dạng "
                "và tự giải thích cách làm."
            )
        suggested_item_ids = tuple(
            item.item_id
            for item in sorted(
                items, key=lambda item: (_sort_rate(item.counts), item.position)
            )
            if item.counts.opportunity_count
            and _correct_rate(item.counts) < _REVIEW_THRESHOLD
        )

    return ChapterGuidance(
        chapter_id=chapter.chapter_id,
        label=chapter.label,
        opportunity_count=n,
        correct_count=counts.correct_count,
        wrong_count=counts.wrong_count,
        unanswered_count=counts.unanswered_count,
        enough_data=enough_data,
        needs_review=needs_review,
        accuracy=_display_accuracy(counts) if enough_data else None,
        reason=reason,
        study_action=action,
        suggested_item_ids=suggested_item_ids,
    )


def build_guidance(evidence: AggregateEvidence) -> Guidance:
    """Suggest chapter practice, never a grade, student label or assignment."""
    items_by_chapter = _validate(evidence)
    teacher_has_submissions = (
        evidence.role == "student"
        or evidence.submitted_count >= _MIN_TEACHER_SUBMISSIONS
    )
    chapters = tuple(
        _chapter_guidance(
            chapter,
            items_by_chapter.get(chapter.chapter_id, []),
            teacher_has_submissions=teacher_has_submissions,
        )
        for chapter in sorted(
            evidence.chapters,
            key=lambda chapter: (_sort_rate(chapter.counts), chapter.chapter_id),
        )
    )
    return Guidance(
        enough_data=any(chapter.enough_data for chapter in chapters),
        chapters=chapters,
        suggested_item_ids=tuple(
            item_id for chapter in chapters for item_id in chapter.suggested_item_ids
        ),
    )
