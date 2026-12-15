"""Individual practice suggestions, not a diagnosis or a class-wide threshold."""

import re

from pydantic import BaseModel, Field, field_serializer

from app.features.learning_guidance import OutcomeCounts

# A summary must not expose the original question. Prefer concepts explicitly
# present in the immutable stem; use the chapter when finer detail is unknown.
TERMS = re.compile(
    r"\b(?:đạo hàm(?: hàm hợp)?|nguyên hàm|tích phân|định lý (?:Pythagore|Pitago|Viète)"
    r"|hàm số (?:bậc nhất|bậc hai|mũ|logarit)|phương trình bậc (?:nhất|hai)"
    r"|cấp số (?:cộng|nhân)|xác suất(?: có điều kiện)?|tổ hợp|chỉnh hợp"
    r"|khóa chính|khóa ngoại|primary key|foreign key|(?:left|right|inner|outer|full) join"
    r"|group by|order by|having|where|đệ quy|tìm kiếm nhị phân"
    r"|thì (?:hiện tại|quá khứ|tương lai) (?:đơn|tiếp diễn|hoàn thành)"
    r"|câu điều kiện loại [0123]|câu bị động|mệnh đề quan hệ)\b",
    re.IGNORECASE,
)


class Evidence(BaseModel):
    assignment_title: str
    position: int
    question: str
    selected_choice_id: str
    correct_choice_id: str
    selected_text: str
    correct_text: str


class Topic(BaseModel):
    chapter: str
    concept: str
    wrong_count: int = 0
    recurring: bool = False
    suggestion: str = ""
    evidence: list[Evidence] = Field(default_factory=list)
    source: str = "local"

    @field_serializer("evidence")
    def hide_examples(self, _examples):
        # Retain the previous list shape for older clients. Raw items, answers and
        # keys belong exclusively to the teacher's per-submission drilldown.
        return []


def stem_concept(question: str, chapter: str) -> str:
    terms = {match.group().casefold() for match in TERMS.finditer(question)}
    if terms:
        # Different casing or order must not split the same concept in the class roll-up.
        return " / ".join(
            term.upper() if term.isascii() else term for term in sorted(terms)[:2]
        )
    return chapter


def suggestion(topic: Topic, strategy: str = "contrast") -> str:
    if strategy == "definition":
        return "Giải thích khái niệm bằng lời của mình, rồi nêu một ví dụ và một phản ví dụ."
    if strategy == "condition":
        return "Gạch chân điều kiện của đề, rồi kiểm tra từng phương án theo các điều kiện đó."
    if strategy == "steps":
        return "Giải lại từng bước, đối chiếu với bài mẫu rồi đổi một dữ kiện để tự kiểm tra."
    return "So sánh các phương án dễ nhầm, giải thích điểm khác nhau rồi luyện thêm một bài cùng dạng."


def group_mistakes(rows, counts: OutcomeCounts) -> list[Topic]:
    """Rows are submitted, scored wrong answers, newest first. Blanks are not errors."""
    if counts.wrong_count == 0:
        return []
    topics = {}
    for chapter_id, chapter, proof in rows:
        concept = stem_concept(proof.question, chapter)
        key = (chapter_id, concept.casefold())
        if key not in topics:
            topics[key] = Topic(chapter=chapter, concept=concept)
        topic = topics[key]
        topic.wrong_count += 1
        if len(topic.evidence) < 3:
            topic.evidence.append(proof)
    for topic in topics.values():
        topic.recurring = topic.wrong_count >= 2
        strategy = (
            "steps"
            if re.search(
                r"đạo hàm|nguyên hàm|tích phân|phương trình|xác suất|tổ hợp",
                topic.concept,
                re.IGNORECASE,
            )
            else "contrast"
        )
        topic.suggestion = suggestion(topic, strategy)
    return sorted(
        topics.values(),
        key=lambda t: (-t.wrong_count, t.chapter.casefold(), t.concept.casefold()),
    )
