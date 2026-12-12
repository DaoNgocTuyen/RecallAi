"""Datalab Markdown -> typed questions, with conservative answer-key handling."""

import re

from app.features.exam_import.content import parse_blocks
from app.features.exam_import.schemas import ExamChoice, ImportedExam, ImportedQuestion

QUESTION = re.compile(
    r"(?im)^[ \t]*(?:#{1,6}\s*)?(?:\*\*)?"
    r"(?:(?:Câu|Cau|Question)\s+)?(\d{1,4})(?:\s*\([^\n)]+\))?\s*[:.)-](?=\s|\*)\s*(?:\*\*)?\s*",
)
OPTION = re.compile(
    r"(?<!\S)(?:[-*]\s*)?(?:[☑☒☐]\s*)?(?:\*\*)?"
    r"\(?(?P<label>[A-F])(?:[.)])(?:\*\*)?\s+",
)
ANSWER_SECTION = re.compile(
    r"(?im)^\s*(?:#{1,6}\s*)?(?:\*\*)?(?:BẢNG\s+)?(?:ĐÁP\s*ÁN|DAP\s*AN|ANSWER\s*KEY)"
    r"(?:\*\*)?\s*[:：]?\s*",
)
INLINE_ANSWER = re.compile(
    r"(?im)^\s*(?:\*\*)?(?:Đáp\s*án|Dap\s*an|Answer)(?:\*\*)?\s*[:：]\s*([A-F])\b[^\n]*",
)
SOLUTION = re.compile(r"(?im)^\s*(?:\*\*)?(?:Lời giải|Hướng dẫn giải|Solution)\b")
PAGE = re.compile(r"(?m)^\s*\{(\d+)\}-+\s*$")


def choice_markers(text: str):
    markers = list(OPTION.finditer(text))
    for start, marker in enumerate(markers):
        if marker.group("label") != "A":
            continue
        sequence = [marker]
        for item in markers[start + 1 :]:
            expected = chr(ord("A") + len(sequence))
            if item.group("label") != expected:
                break
            sequence.append(item)
        if len(sequence) >= 2:
            return sequence
    return []


def parse_exam(result: dict, source_name: str, max_pages: int) -> ImportedExam:
    markdown = str(result.get("markdown") or "")
    images = result.get("images") if isinstance(result.get("images"), dict) else {}
    # A printed global answer section is separated before looking for question numbers.
    # A single inline "Đáp án: B" belongs to its question, not to a global section.
    keys = {}
    for heading in ANSWER_SECTION.finditer(markdown):
        tail = markdown[heading.end() :]
        pairs = re.findall(r"(?<!\d)(\d{1,4})\s*[-.:)]?\s*([A-F])\b", tail)
        if len(pairs) >= 2 and not QUESTION.search(tail):
            keys = {int(n): answer for n, answer in pairs}
            markdown = markdown[: heading.start()]
            break
    pages = [(m.start(), int(m.group(1)) + 1) for m in PAGE.finditer(markdown)]
    matches = list(QUESTION.finditer(markdown))
    questions, warnings = [], []
    for index, match in enumerate(matches):
        number = int(match.group(1))
        chunk = markdown[
            match.end() : matches[index + 1].start()
            if index + 1 < len(matches)
            else None
        ]
        answer_match = INLINE_ANSWER.search(chunk)
        answer = answer_match.group(1) if answer_match else keys.get(number)
        if answer_match:
            chunk = chunk[: answer_match.start()]
        solution = SOLUTION.search(chunk)
        if solution:
            chunk = chunk[: solution.start()]
        markers = choice_markers(chunk)
        if len(markers) < 2:
            warnings.append(
                f"Câu {number}: chưa tách đủ lựa chọn, không đưa vào bài làm."
            )
            continue
        body, problems = parse_blocks(chunk[: markers[0].start()], images)
        # OCR reading order can place a shared figure below all answer rows.
        # Only relocate a separate image paragraph after a non-empty last option;
        # inline images (including image-only choices) stay with their option.
        last_tail = chunk[markers[-1].end() :]
        shared = re.search(r"\n[ \t]*\n(?=!\[)", last_tail)
        if shared and last_tail[: shared.start()].strip():
            split_at = markers[-1].end() + shared.start()
            shared_blocks, shared_warnings = parse_blocks(chunk[split_at:], images)
            body.extend(shared_blocks)
            problems.extend(shared_warnings)
            problems.append(
                "Hình nằm sau các lựa chọn đã được ghép vào câu hỏi; kiểm tra vị trí với đề gốc."
            )
            chunk = chunk[:split_at]
        choices = []
        for i, marker in enumerate(markers):
            end = markers[i + 1].start() if i + 1 < len(markers) else len(chunk)
            blocks, issues = parse_blocks(chunk[marker.end() : end], images)
            problems.extend(issues)
            choices.append(ExamChoice(id=marker.group("label"), blocks=blocks))
        if not body or any(not c.blocks for c in choices):
            warnings.append(f"Câu {number}: nội dung trống, cần xem lại đề gốc.")
            continue
        if answer not in {c.id for c in choices}:
            answer = None
        page = next((p for pos, p in reversed(pages) if pos < match.start()), 1)
        questions.append(
            ImportedQuestion(
                id=f"q-{len(questions) + 1}",
                number=number,
                page=page,
                blocks=body,
                choices=choices,
                correct_choice_id=answer,
                answer_source="printed_key" if answer else "none",
                warnings=list(dict.fromkeys(problems)),
            )
        )
    warnings.append(
        f"Lượt đọc giới hạn {max_pages} trang đầu. Hãy đối chiếu số câu với đề gốc."
    )
    warnings.append(
        "Dấu khoanh/tick không được dùng làm đáp án. Kiểm tra nội dung và đáp án trước khi làm."
    )
    return ImportedExam(
        title=source_name.rsplit(".", 1)[0],
        source_name=source_name,
        questions=questions,
        warnings=warnings,
    )
