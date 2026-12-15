"""Preserve content order, including media inside answer options."""

import base64
import io
import re
from pathlib import PurePosixPath

from bs4 import BeautifulSoup
from PIL import Image

from app.features.exam_import.schemas import ContentBlock

IMAGE = r"!\[(?P<alt>[^\]]*)\]\((?P<name>[^)]+)\)"
TABLE = r"(?:^[ \t]*\|[^\n]*\|[ \t]*$\n?){2,}"
HTML_TABLE = r"<table\b[^>]*>.*?</table>"
DISPLAY_MATH = r"\$\$(?P<dollar>.*?)\$\$|\\\[(?P<bracket>.*?)\\\]"
SPECIAL = re.compile(
    f"(?P<image>{IMAGE})|(?P<table>{TABLE})|(?P<htmltable>{HTML_TABLE})|"
    f"(?P<math>{DISPLAY_MATH})",
    re.MULTILINE | re.DOTALL | re.IGNORECASE,
)


def clean_text(text: str) -> str:
    text = re.sub(r"<math[^>]*>(.*?)</math>", r"$\1$", text, flags=re.DOTALL)
    text = BeautifulSoup(text, "html.parser").get_text(" ")
    text = re.sub(r"(?m)^\s*\{\d+\}-+\s*$", "", text)
    text = text.replace("☑", "").replace("☒", "").replace("☐", "")
    text = text.replace("**", "").replace("__", "")
    return text.strip()


def table_rows(source: str) -> list[list[str]]:
    if source.lstrip().startswith("<"):
        soup = BeautifulSoup(source, "html.parser")
        # Expand spans into blank cells, so a merged header cannot shift later columns.
        grid: dict[tuple[int, int], str] = {}
        for row_index, row in enumerate(soup.find_all("tr")[:100]):
            col = 0
            for cell in row.find_all(["th", "td"], recursive=False)[:30]:
                while (row_index, col) in grid:
                    col += 1
                try:
                    rowspan = min(100, max(1, int(cell.get("rowspan", 1))))
                    colspan = min(30, max(1, int(cell.get("colspan", 1))))
                except (ValueError, TypeError):
                    rowspan = colspan = 1
                for dr in range(rowspan):
                    for dc in range(colspan):
                        grid[row_index + dr, col + dc] = (
                            clean_text(str(cell)) if dr == dc == 0 else ""
                        )
                col += colspan
        if not grid:
            return []
        height = min(100, max(r for r, _ in grid) + 1)
        width = min(30, max(c for _, c in grid) + 1)
        return [[grid.get((r, c), "") for c in range(width)] for r in range(height)]
    rows = []
    for line in source.splitlines():
        cells = re.split(r"(?<!\\)\|", line.strip().strip("|"))
        if all(re.fullmatch(r"\s*:?-{3,}:?\s*", c) for c in cells):
            continue
        rows.append([clean_text(c).replace(r"\|", "|") for c in cells])
    return rows


def image_block(name: str, images: dict, alt: str) -> ContentBlock | None:
    name = PurePosixPath(name).name
    encoded = images.get(name)
    if not isinstance(encoded, str) or len(encoded) > 16_000_000:
        return None
    try:
        raw = base64.b64decode(encoded, validate=True)
        with Image.open(io.BytesIO(raw)) as image:
            if image.width * image.height > 20_000_000:
                return None
            image.load()
            mime = {"PNG": "image/png", "JPEG": "image/jpeg", "WEBP": "image/webp"}.get(
                image.format,
            )
        if not mime:
            return None
    except (ValueError, OSError, Image.DecompressionBombError):
        return None
    return ContentBlock(type="image", data=f"data:{mime};base64,{encoded}", alt=alt)


def parse_blocks(source: str, images: dict) -> tuple[list[ContentBlock], list[str]]:
    blocks, warnings = [], []
    offset = 0

    def append_text(value):
        value = clean_text(value)
        if value:
            blocks.append(ContentBlock(type="text", text=value))

    for match in SPECIAL.finditer(source):
        append_text(source[offset : match.start()])
        offset = match.end()
        if match.group("image"):
            block = image_block(match.group("name"), images, match.group("alt"))
            if block:
                blocks.append(block)
            else:
                warnings.append(
                    "Có hình chưa trích xuất được; đối chiếu đề gốc trước khi làm."
                )
                blocks.append(ContentBlock(type="text", text="[Hình chưa tải được]"))
        elif match.group("math"):
            formula = (match.group("dollar") or match.group("bracket") or "").strip()
            if formula:
                blocks.append(ContentBlock(type="math", text=formula))
            else:
                warnings.append("Đã bỏ qua công thức trống; hãy đối chiếu đề gốc.")
        else:
            rows = table_rows(match.group(0))
            # Preserve empty cells for alignment, but not a wholly empty OCR table.
            if any(cell.strip() for row in rows for cell in row):
                blocks.append(ContentBlock(type="table", rows=rows))
            else:
                warnings.append("Đã bỏ qua bảng trống; hãy đối chiếu đề gốc.")
    append_text(source[offset:])
    return blocks, list(dict.fromkeys(warnings))
