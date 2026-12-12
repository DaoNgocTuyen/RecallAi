"""Generate an explicitly illustrative exam image and shared renderer fixture."""

import base64
import io
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[3]
ASSETS = ROOT / "frontend/flutter_app/assets/exam_import"
FONT = ROOT / "frontend/flutter_app/assets/fonts/Inter.ttf"


def main():
    ASSETS.mkdir(parents=True, exist_ok=True)
    image = Image.new("RGB", (560, 340), "white")
    draw = ImageDraw.Draw(image)
    font = ImageFont.truetype(str(FONT), 24)
    draw.line([(100, 60), (100, 270), (420, 270), (100, 60)], fill="#17332d", width=4)
    draw.line([(100, 245), (125, 245), (125, 270)], fill="#087f69", width=3)
    for point, label in [
        ((65, 275), "A"),
        ((65, 25), "B"),
        ((430, 260), "C"),
        ((55, 150), "3"),
        ((260, 285), "4"),
    ]:
        draw.text(point, label, font=font, fill="#17332d")
    buffer = io.BytesIO()
    image.save(buffer, "PNG")
    data = "data:image/png;base64," + base64.b64encode(buffer.getvalue()).decode()

    def text(value):
        return {"type": "text", "text": value}

    def choices(values):
        return [
            {"id": chr(65 + i), "blocks": [text(value)]}
            for i, value in enumerate(values)
        ]

    exam = {
        "schema_version": 1,
        "title": "Đề mẫu · Công thức, bảng và hình",
        "source_name": "de-minh-hoa.png",
        "engine": "sample",
        "warnings": [
            "Đây là dữ liệu minh họa để thử bộ render, không phải kết quả OCR vừa chạy."
        ],
        "questions": [
            {
                "id": "q-1",
                "number": 1,
                "page": 1,
                "blocks": [
                    text("Cho tam giác ABC vuông tại A, $AB=3$, $AC=4$. Tính $BC$."),
                    {"type": "image", "data": data, "alt": "Tam giác ABC vuông tại A"},
                    {"type": "math", "text": r"BC=\sqrt{AB^2+AC^2}"},
                ],
                "choices": choices(["5", "7", "12", "25"]),
                "correct_choice_id": "A",
                "answer_source": "printed_key",
                "warnings": [],
            },
            {
                "id": "q-2",
                "number": 2,
                "page": 1,
                "blocks": [
                    text("Theo bảng, giá trị lớn nhất của $y$ là bao nhiêu?"),
                    {
                        "type": "table",
                        "rows": [["$x$", "1", "2", "3"], ["$y$", "2", "6", "4"]],
                    },
                ],
                "choices": choices(["4", "6", "3", "2"]),
                "correct_choice_id": "B",
                "answer_source": "printed_key",
                "warnings": [],
            },
            {
                "id": "q-3",
                "number": 3,
                "page": 1,
                "blocks": [text("Thử trạng thái chưa có đáp án: chọn một biểu thức.")],
                "choices": choices([r"$\frac{1}{2}$", r"$\sqrt{2}$", "$2^3$", "$x+1$"]),
                "correct_choice_id": None,
                "answer_source": "none",
                "warnings": [],
            },
        ],
    }
    (ASSETS / "sample_exam.json").write_text(
        json.dumps(exam, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    sheet = Image.new("RGB", (1400, 1500), "white")
    painter = ImageDraw.Draw(sheet)
    font = ImageFont.truetype(str(FONT), 32)
    lines = [
        "DE MINH HOA RECALLAI - KHONG PHAI DE THI THAT",
        "",
        "Cau 1. Tam giac ABC vuong tai A, AB = 3, AC = 4. Tinh BC.",
        "A. 5          B. 7          C. 12          D. 25",
    ]
    y = 40
    for line in lines:
        painter.text((50, y), line, font=font, fill="black")
        y += 55
    sheet.paste(image, (100, 280))
    for y, line in [
        (700, "Cau 2. Ket qua cua 2 + 3 la bao nhieu?"),
        (760, "A. 4          B. 5          C. 6          D. 7"),
        (900, "Cau 3. Chon mot bieu thuc (chua co dap an)."),
        (960, "A. x + 1      B. x - 1      C. 2x      D. x/2"),
        (1150, "DAP AN"),
        (1210, "1-A  2-B"),
    ]:
        painter.text((50, y), line, font=font, fill="black")
    destination = Path(__file__).parent / "fixtures"
    destination.mkdir(exist_ok=True)
    sheet.save(destination / "exam_import_demo.png")
    print("Generated renderer fixture and illustrative upload image.")


if __name__ == "__main__":
    main()
