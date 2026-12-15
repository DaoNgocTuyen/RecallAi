import asyncio
import base64
import io

import httpx
import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app.core.config import Settings
from app.features.exam_import import router as import_router
from app.features.exam_import.parser import parse_exam
from app.features.exam_import.provider import ImportFailure, convert_document
from app.main import create_app


def png():
    buffer = io.BytesIO()
    Image.new("RGB", (40, 40), "white").save(buffer, format="PNG")
    return buffer.getvalue()


def test_blocks_and_choice_media_survive_without_guessing_handwritten_answer():
    exam = parse_exam(
        {
            "markdown": r"""{0}------------------------------------------------
Câu 1. Cho $x < 2$. Tính:
$$\frac{1}{2}$$
| x | y |
| --- | --- |
| 1 | 2 |
A. ![Hình A](a.png)
☑ B. $\sqrt{2}$
C. Không xác định
Câu 2. Chọn đáp án.
A. Một
B. Hai
Đáp án: B
""",
            "images": {"a.png": base64.b64encode(png()).decode()},
        },
        "de.png",
        6,
    )
    assert len(exam.questions) == 2
    q = exam.questions[0]
    assert [b.type for b in q.blocks] == ["text", "math", "table"]
    assert q.blocks[2].rows == [["x", "y"], ["1", "2"]]
    assert q.choices[0].blocks[0].type == "image"
    assert q.choices[1].blocks[0].text == r"$\sqrt{2}$"
    assert q.correct_choice_id is None
    assert exam.questions[1].correct_choice_id == "B"


def test_global_printed_key_and_multiple_pages_do_not_create_fake_questions():
    exam = parse_exam(
        {
            "markdown": """{0}------------
Câu 1. Câu đầu?
A. Một B. Hai C. Ba D. Bốn
{1}------------
Câu 2. Câu tiếp?
A. Có
B. Không
ĐÁP ÁN
1-A 2-B
"""
        },
        "de.pdf",
        6,
    )
    assert [q.page for q in exam.questions] == [1, 2]
    assert [q.correct_choice_id for q in exam.questions] == ["A", "B"]
    assert all(q.answer_source == "printed_key" for q in exam.questions)


def test_html_table_and_missing_image_are_visible_not_silently_discarded():
    exam = parse_exam(
        {
            "markdown": """Câu 1. Bảng:
<table><tr><th colspan="2">Nhóm</th></tr><tr><td>1</td><td>2</td></tr></table>
![Hình](missing.png)
A. Có
B. Không
"""
        },
        "de.png",
        6,
    )
    q = exam.questions[0]
    assert q.blocks[1].rows == [["Nhóm", ""], ["1", "2"]]
    assert q.warnings
    assert q.blocks[-1].text == "[Hình chưa tải được]"


def test_invalid_question_is_reported_and_invalid_key_stays_unknown():
    exam = parse_exam(
        {
            "markdown": """Câu 1. Không có phương án.
Câu 2. Câu hợp lệ.
A. Một
B. Hai
Đáp án: D
"""
        },
        "de.pdf",
        6,
    )
    assert len(exam.questions) == 1
    assert exam.questions[0].correct_choice_id is None
    assert any("Câu 1" in w for w in exam.warnings)


def test_recorded_datalab_reading_order_and_ascii_answer_heading():
    exam = parse_exam(
        {
            "markdown": "Cau 1. Tam giac.\n\n- A. 5 B. 7 C. 12 D. 25\n\n"
            "![](figure.png)\n\nCau 2. Tinh.\nA. 4 B. 5\n\nDAP AN\n\n1-A 2-B",
            "images": {"figure.png": base64.b64encode(png()).decode()},
        },
        "de.png",
        6,
    )
    assert [q.correct_choice_id for q in exam.questions] == ["A", "B"]
    assert exam.questions[0].blocks[-1].type == "image"
    assert exam.questions[0].warnings
    assert exam.questions[0].choices[-1].blocks[0].text == "25"
    assert all(b.type != "image" for b in exam.questions[0].choices[-1].blocks)


def test_extract_omits_blank_ocr_blocks_but_keeps_content_order(monkeypatch):
    async def fake_convert(content, extension, mime, settings):
        return {
            "markdown": r"""Cau 1. Tinh $$   $$ x
|     |     |
| --- | --- |
$$0$$
A. 2 \[  \]
B. <table><tr><td>&nbsp;</td></tr></table> 3
Cau 2. Chon
A. $$$$
B. 10
Cau 3. Tinh
A. 55
B. 1
DAP AN
1-A 2-B 3-B
"""
        }

    monkeypatch.setattr(import_router, "convert_document", fake_convert)
    with TestClient(create_app(Settings())) as client:
        response = client.post(
            "/api/v1/exam-import/extract", files={"file": ("demo.png", png())}
        )
    assert response.status_code == 200
    exam = response.json()
    assert [q["number"] for q in exam["questions"]] == [1, 3]
    assert [q["correct_choice_id"] for q in exam["questions"]] == ["A", "B"]
    q = exam["questions"][0]
    assert [(b["type"], b["text"]) for b in q["blocks"]] == [
        ("text", "Tinh"),
        ("text", "x"),
        ("math", "0"),
    ]
    assert [[b["text"] for b in c["blocks"]] for c in q["choices"]] == [["2"], ["3"]]
    assert len(q["warnings"]) == 2  # One warning per kind, not per blank block.
    assert not exam["questions"][1]["warnings"]
    assert any("Câu 2" in warning for warning in exam["warnings"])


@pytest.mark.parametrize(
    "blank",
    [r"\[  \]", "$$  $$", "|   |\n| --- |", "<table><tr><td> </td></tr></table>"],
)
def test_empty_ocr_question_body_is_reported_not_imported(blank):
    exam = parse_exam({"markdown": f"Cau 1. {blank}\nA. 1\nB. 2"}, "demo.pdf", 1)
    assert not exam.questions
    assert any("Câu 1" in warning for warning in exam.warnings)


def test_provider_submit_poll_and_no_key_in_errors():
    calls = []

    def upstream(request):
        calls.append(request)
        if request.method == "POST":
            assert request.headers["X-API-Key"] == "test-secret"
            return httpx.Response(
                200,
                json={
                    "success": True,
                    "request_check_url": "https://www.datalab.to/api/v1/convert/job",
                },
            )
        return httpx.Response(200, json={"status": "complete", "markdown": "content"})

    settings = Settings(datalab_api_key="test-secret")
    result = asyncio.run(
        convert_document(
            png(), "png", "image/png", settings, transport=httpx.MockTransport(upstream)
        )
    )
    assert result["markdown"] == "content"
    assert len(calls) == 2


def test_provider_rejects_poll_url_outside_datalab():
    def upstream(request):
        return httpx.Response(
            200, json={"request_check_url": "https://evil.example/api/v1/leak"}
        )

    with pytest.raises(ImportFailure, match="datalab_invalid_response"):
        asyncio.run(
            convert_document(
                png(),
                "png",
                "image/png",
                Settings(datalab_api_key="test-secret"),
                transport=httpx.MockTransport(upstream),
            )
        )


def test_upload_validates_file_before_provider_and_returns_typed_exam(monkeypatch):
    calls = []

    async def fake_convert(content, extension, mime, settings):
        calls.append(extension)
        return {"markdown": "Câu 1. Chọn?\nA. Có\nB. Không"}

    monkeypatch.setattr(import_router, "convert_document", fake_convert)
    with TestClient(create_app(Settings())) as client:
        status = client.get("/api/v1/exam-import/status")
        assert status.json()["engine"] == "datalab"
        for filename, content in [
            ("bad.png", b"fake"),
            ("bad.exe", b"fake"),
            ("bad.pdf", b"fake"),
        ]:
            response = client.post(
                "/api/v1/exam-import/extract", files={"file": (filename, content)}
            )
            assert response.status_code == 415
        assert not calls
        response = client.post(
            "/api/v1/exam-import/extract", files={"file": ("de.png", png())}
        )
    assert response.status_code == 200
    assert response.headers["cache-control"] == "no-store"
    assert response.json()["schema_version"] == 1
    assert response.json()["questions"][0]["correct_choice_id"] is None
    assert calls == ["png"]


def test_missing_configuration_is_explicit(monkeypatch):
    with TestClient(create_app(Settings(datalab_api_key=None))) as client:
        response = client.post(
            "/api/v1/exam-import/extract", files={"file": ("de.png", png())}
        )
    assert response.status_code == 503
    assert response.json()["detail"] == "datalab_not_configured"
