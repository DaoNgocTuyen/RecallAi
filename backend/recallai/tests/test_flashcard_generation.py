"""Exercise real FastAPI routes offline with synthetic identities, OCR and Groq."""

import io
import json
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
import sqlalchemy as sa
from fastapi.testclient import TestClient
from PIL import Image
from pydantic import SecretStr
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.core.config import Settings
from app.database.base import Base
from app.database.session import get_db_session
from app.features.accounts.router import get_auth
from app.features.classrooms import flashcard_generation as fg
from app.features.exam_import.provider import ImportFailure
from app.integrations import groq_flashcards as groq
from app.main import create_app

DECK = "/api/v1/me/flashcard-decks"
GENERATE = DECK + "/generate"
STUDENT = {"Authorization": "Bearer alice"}
BODY = {"description": "Ôn khóa chính", "count": "1"}


def cards(n):
    return [{"front": f"  Câu {i}?", "back": f"Đáp án {i}"} for i in range(n)]


def upstream(data, finish="stop"):
    return httpx.Response(
        200,
        json={
            "choices": [
                {"finish_reason": finish, "message": {"content": json.dumps(data)}}
            ]
        },
    )


@pytest.fixture
def api(monkeypatch):
    settings = Settings(
        _env_file=None,
        database_url=None,
        supabase_url=None,
        supabase_publishable_key=None,
        datalab_api_key=None,
        geometry_api_key=None,
        groq_api_key=SecretStr("test-key"),
    )
    engine = sa.create_engine(
        "sqlite://",
        poolclass=StaticPool,
        connect_args={"check_same_thread": False},
        execution_options={"schema_translate_map": {"recallai": None}},
    )
    ids = {name: uuid4() for name in ("teacher", "alice", "bob", "unverified")}
    with engine.begin() as conn:
        conn.exec_driver_sql("PRAGMA foreign_keys=ON")
        conn.exec_driver_sql(
            "CREATE TABLE users (id CHAR(32) PRIMARY KEY, full_name TEXT, "
            "preferred_workspace TEXT, workspace_selected_at DATETIME, "
            "created_at DATETIME, updated_at DATETIME)"
        )
        for name, uid in ids.items():
            conn.exec_driver_sql(
                "INSERT INTO users(id,preferred_workspace,workspace_selected_at) "
                "VALUES (?,?,CURRENT_TIMESTAMP)",
                (uid.hex, "teacher" if name == "teacher" else "student"),
            )
    Base.metadata.create_all(
        engine, tables=[t for t in Base.metadata.sorted_tables if t.name != "users"]
    )

    def db():
        with Session(engine) as session:
            yield session

    def auth(method, route, *, access_token):
        assert (method, route) == ("GET", "user")
        return {
            "id": str(ids[access_token]),
            "email": access_token + "@example.com",
            "email_confirmed_at": None if access_token == "unverified" else "confirmed",
        }

    stub = SimpleNamespace(
        response=upstream({"cards": cards(1)}),
        requests=[],
        settings=settings,
        ids=ids,
    )

    def respond(request):
        stub.requests.append(request)
        if isinstance(stub.response, Exception):
            raise stub.response
        return stub.response

    async def send(*args):
        return await groq.generate_cards(*args, transport=httpx.MockTransport(respond))

    monkeypatch.setattr(fg, "generate_cards", send)
    app = create_app(settings)
    app.dependency_overrides[get_db_session] = db
    app.dependency_overrides[get_auth] = lambda: SimpleNamespace(request=auth)
    with TestClient(app) as client:
        stub.client = client
        stub.gate = app.state.flashcard_gate
        yield stub
    engine.dispose()


def error(response, code, detail):
    assert response.status_code == code
    assert response.json() == {"detail": detail}
    assert response.headers["cache-control"] == "no-store"


def test_authenticated_verified_student_only(api):
    for headers, status, detail in [
        ({}, 401, "invalid_session"),
        ({"Authorization": "Bearer teacher"}, 403, "student_workspace_required"),
        ({"Authorization": "Bearer unverified"}, 403, "verified_email_required"),
    ]:
        error(api.client.post(GENERATE, headers=headers, data=BODY), status, detail)
    assert not api.requests


@pytest.mark.parametrize("value", [None, "0", "11", "-1", "1.5", "1.0", "ten"])
def test_invalid_count_rejected_before_groq(api, value):
    body = {"description": "Ôn SQL"}
    if value is not None:
        body["count"] = value
    error(api.client.post(GENERATE, headers=STUDENT, data=body), 422, "invalid_input")
    assert not api.requests


def test_material_required_and_description_bounded(api):
    for description, reason in [
        ("  ", "missing_material"),
        ("a" * 1001, "invalid_input"),
    ]:
        response = api.client.post(
            GENERATE, headers=STUDENT, data={**BODY, "description": description}
        )
        error(response, 422, reason)
    assert not api.requests


def test_description_only_and_one_request_per_student(api):
    response = api.client.post(GENERATE, headers=STUDENT, data=BODY)
    assert response.status_code == 200
    assert response.json() == {
        "cards": [{"front": "Câu 0?", "back": "Đáp án 0"}],
        "source_truncated": False,
    }
    assert response.headers["cache-control"] == "no-store"
    error(api.client.post(GENERATE, headers=STUDENT, data=BODY), 429, "generation_busy")
    assert len(api.requests) == 1
    assert api.client.get(DECK, headers=STUDENT).json()["total"] == 0


def test_in_flight_generation_rejected(api):
    with api.gate.slot(api.ids["alice"]):
        error(
            api.client.post(GENERATE, headers=STUDENT, data=BODY),
            429,
            "generation_busy",
        )
    assert not api.requests


def test_txt_and_topic_truncate_long_material_but_keep_relevant_excerpt(api):
    api.response = upstream({"cards": cards(10)})
    source = "\ufeff" + "Hàng dữ liệu. " * 800 + "Khóa chính không được NULL."
    response = api.client.post(
        GENERATE,
        headers=STUDENT,
        data={**BODY, "count": "10"},
        files={"file": ("private-file.TXT", source.encode())},
    )
    assert response.status_code == 200
    assert len(response.json()["cards"]) == 10
    assert response.json()["source_truncated"]
    (request,) = api.requests
    assert request.method == "POST" and str(request.url) == groq.URL
    assert request.headers["Authorization"] == "Bearer test-key"
    payload = json.loads(request.content)
    assert payload["model"] == groq.MODEL
    assert "tools" not in payload and payload["max_completion_tokens"] <= 2080
    assert payload["response_format"]["json_schema"]["strict"] is True
    prompt = payload["messages"][1]["content"]
    assert "Khóa chính không được NULL." in prompt and BODY["description"] in prompt
    assert "private-file" not in prompt and "alice@example.com" not in prompt
    assert len(prompt.encode()) < groq.INPUT_BYTES + 100


@pytest.mark.parametrize("ext", ["pdf", "png", "jpg", "jpeg", "webp"])
def test_document_only_ocr_text_and_no_media_or_identity_forwarded(
    api, monkeypatch, ext
):
    if ext == "pdf":
        file = b"%PDF-1.7 test"
    else:
        image = io.BytesIO()
        fmt = "JPEG" if ext in {"jpg", "jpeg"} else ext.upper()
        Image.new("RGB", (4, 5)).save(image, format=fmt)
        file = image.getvalue()

    async def ocr(content, extension, mime, settings):
        assert content == file and extension == ext
        assert settings.datalab_max_pages == 6
        return {
            "markdown": "{0}-----\nThuật toán ![](image-secret.png)\n**Sắp xếp**",
            "images": {"image-secret.png": "private-pixels"},
        }

    monkeypatch.setattr(fg, "convert_document", ocr)
    api.settings.datalab_max_pages = 50
    response = api.client.post(
        GENERATE,
        headers=STUDENT,
        data={"count": "1"},
        files={"file": (f"notes.{ext}", file)},
    )
    assert response.status_code == 200
    (request,) = api.requests
    prompt = json.loads(request.content)["messages"][1]["content"]
    assert "Thuật toán" in prompt and "Sắp xếp" in prompt
    assert "private-pixels" not in prompt and "image-secret" not in prompt


def test_no_ocr_text_does_not_fall_back_to_description(api, monkeypatch):
    async def blank(*args):
        return {"markdown": "{0}-----\n![](x.png)"}

    monkeypatch.setattr(fg, "convert_document", blank)
    response = api.client.post(
        GENERATE,
        headers=STUDENT,
        data=BODY,
        files={"file": ("notes.pdf", b"%PDF-1.7")},
    )
    error(response, 422, "no_text")
    assert not api.requests


@pytest.mark.parametrize(
    "filename,source,status,detail",
    [
        ("a.zip", b"data", 415, "unsupported_file"),
        ("a.pdf", b"fake", 415, "invalid_file"),
        ("a.txt", b"", 400, "empty_file"),
        ("a.txt", b"\xff\xfe", 415, "invalid_file"),
        ("a.png", b"not a picture", 415, "invalid_file"),
        ("a.txt", b"   ", 422, "no_text"),
    ],
)
def test_reject_bad_files_without_spending_quota(api, filename, source, status, detail):
    response = api.client.post(
        GENERATE, headers=STUDENT, data=BODY, files={"file": (filename, source)}
    )
    error(response, status, detail)
    assert not api.requests


@pytest.mark.parametrize("excess", [1, 70_000])
def test_file_size_and_multipart_stream_limit(api, excess):
    response = api.client.post(
        GENERATE,
        headers=STUDENT,
        data=BODY,
        files={"file": ("large.txt", b"x" * (fg.MAX_BYTES + excess))},
    )
    error(response, 413, "file_too_large")
    assert not api.requests


def test_key_selection_and_missing_key_prevents_ocr(api):
    api.settings.geometry_api_key = SecretStr("gsk_synthetic")
    assert groq.groq_key(api.settings) == "test-key"
    api.settings.groq_api_key = None
    assert groq.groq_key(api.settings) == "gsk_synthetic"
    api.settings.geometry_api_key = SecretStr("different-provider")
    response = api.client.post(
        GENERATE,
        headers=STUDENT,
        data=BODY,
        files={"file": ("notes.pdf", b"%PDF-1.7")},
    )
    error(response, 503, "groq_not_configured")
    assert not api.requests


def test_ocr_quota_skips_groq(api, monkeypatch):
    async def limited(*args):
        raise ImportFailure("datalab_limit", 429)

    monkeypatch.setattr(fg, "convert_document", limited)
    response = api.client.post(
        GENERATE, headers=STUDENT, data=BODY, files={"file": ("a.pdf", b"%PDF-1.5")}
    )
    error(response, 429, "datalab_limit")
    assert not api.requests


@pytest.mark.parametrize(
    "upstream_response,status,detail",
    [
        (httpx.Response(429, text="private"), 429, "groq_limit"),
        (httpx.Response(403, text="private"), 503, "groq_configuration"),
        (httpx.Response(500, text="private"), 502, "groq_unavailable"),
        (httpx.ReadTimeout("private"), 504, "groq_timeout"),
        (httpx.ConnectError("private"), 502, "groq_unavailable"),
        (httpx.Response(200, text="not JSON"), 502, "groq_invalid_response"),
        (upstream({"cards": []}), 422, "insufficient_material"),
        (upstream({"cards": cards(2)}), 502, "groq_invalid_response"),
        (
            upstream({"cards": [{"front": " ", "back": "X"}]}),
            502,
            "groq_invalid_response",
        ),
        (upstream({"cards": cards(1)}, "length"), 502, "groq_invalid_response"),
    ],
)
def test_provider_errors_are_safe_and_never_retried(
    api, upstream_response, status, detail
):
    api.response = upstream_response
    error(api.client.post(GENERATE, headers=STUDENT, data=BODY), status, detail)
    assert len(api.requests) == 1


def test_duplicate_questions_rejected(api):
    api.response = upstream({"cards": cards(1) * 2})
    response = api.client.post(GENERATE, headers=STUDENT, data={**BODY, "count": "2"})
    error(response, 502, "groq_invalid_response")


def test_save_all_once_in_order_retry_is_private_and_idempotent(api):
    body = {"name": "SQL", "cards": cards(10), "client_request_id": str(uuid4())}
    post = api.client.post
    saved = post(DECK, headers=STUDENT, json=body)
    assert saved.status_code == 201
    retry = post(DECK, headers=STUDENT, json=body)
    assert retry.status_code == 200 and retry.json() == saved.json()
    assert api.client.get(DECK, headers=STUDENT).json()["total"] == 1
    path = DECK + "/" + saved.json()["id"] + "/cards"
    restored = api.client.get(path, headers=STUDENT).json()
    assert restored["total"] == 10
    assert [row["front"] for row in restored["items"]] == [
        c["front"].strip() for c in body["cards"]
    ]
    error(
        post(DECK, headers=STUDENT, json={**body, "cards": cards(2)}),
        409,
        "deck_request_conflict",
    )
    bob = {"Authorization": "Bearer bob"}
    assert api.client.get(path, headers=bob).status_code == 404
    other = post(DECK, headers=bob, json=body)
    assert other.status_code == 201 and other.json()["id"] != saved.json()["id"]


def test_invalid_batch_never_creates_partial_deck(api):
    key = str(uuid4())
    for extra in [
        {"cards": []},
        {"cards": cards(1)},
        {"client_request_id": key},
        {"client_request_id": key, "cards": cards(11)},
        {"client_request_id": key, "cards": cards(3) + [{"front": "x", "back": " "}]},
    ]:
        response = api.client.post(DECK, headers=STUDENT, json={"name": "SQL", **extra})
        error(response, 422, "invalid_input")
    assert api.client.get(DECK, headers=STUDENT).json()["total"] == 0


def test_file_only_excerpts_cover_end_and_bound_escaped_utf8():
    source = "Đầu tài liệu " + 'dữ liệu "A"\n\\' * 4000 + "Đoạn kết luận"
    excerpt, clipped = groq.excerpt(source, "")
    assert clipped and "Đầu tài liệu" in excerpt and "Đoạn kết luận" in excerpt
    assert groq.encoded_size(excerpt) <= groq.INPUT_BYTES


def test_quota_cooldown_does_not_block_another_student(api):
    api.response = httpx.Response(429, headers={"Retry-After": "45"})
    limited = api.client.post(GENERATE, headers=STUDENT, data=BODY)
    error(limited, 429, "groq_limit")
    assert limited.headers["retry-after"] == "45"
    api.response = upstream({"cards": cards(1)})
    duplicate = api.client.post(GENERATE, headers=STUDENT, data=BODY)
    error(duplicate, 429, "generation_busy")
    assert 0 < int(duplicate.headers["retry-after"]) <= 45
    bob = api.client.post(GENERATE, headers={"Authorization": "Bearer bob"}, data=BODY)
    assert bob.status_code == 200 and len(api.requests) == 2


def test_corrupt_png_is_rejected_before_ocr(api):
    image = io.BytesIO()
    Image.new("RGB", (4, 4)).save(image, format="PNG")
    data = bytearray(image.getvalue())
    data[data.index(b"IDAT") + 5] ^= 1
    response = api.client.post(
        GENERATE, headers=STUDENT, data=BODY, files={"file": ("bad.png", bytes(data))}
    )
    error(response, 415, "invalid_file")
    assert not api.requests
