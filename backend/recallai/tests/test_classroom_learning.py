import base64
import io
import json
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
import sqlalchemy as sa
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.core.config import Settings
from app.database.base import Base
from app.database.session import get_db_session
from app.features.accounts.router import get_auth
from app.features.classrooms import assignments, classes, member_insights, results
from app.integrations import groq_insights
from app.main import create_app

API = "/api/v1"
TEACHERS = {"teacher", "other_teacher"}
USERS = (
    "teacher",
    "other_teacher",
    "alice",
    "bob",
    "carol",
    "unverified",
    "alias",
    "clone",
)


@pytest.fixture
def world():
    engine = sa.create_engine(
        "sqlite://",
        poolclass=StaticPool,
        connect_args={"check_same_thread": False},
        execution_options={"schema_translate_map": {"recallai": None}},
    )
    identities = {name: uuid4() for name in USERS}

    @sa.event.listens_for(engine, "connect")
    def foreign_keys(conn, _):
        conn.execute("PRAGMA foreign_keys=ON")

    with engine.begin() as conn:
        conn.exec_driver_sql(
            "CREATE TABLE users (id CHAR(32) PRIMARY KEY, full_name TEXT, "
            "preferred_workspace TEXT, workspace_selected_at DATETIME, "
            "created_at DATETIME, updated_at DATETIME)"
        )
        for name, uid in identities.items():
            conn.exec_driver_sql(
                "INSERT INTO users(id, full_name, preferred_workspace, workspace_selected_at) "
                "VALUES (?,?,?,CURRENT_TIMESTAMP)",
                (uid.hex, name, "teacher" if name in TEACHERS else "student"),
            )
    Base.metadata.create_all(
        engine, tables=[t for t in Base.metadata.sorted_tables if t.name != "users"]
    )
    app = create_app(
        Settings(
            _env_file=None,
            database_url=None,
            supabase_url=None,
            supabase_publishable_key=None,
        )
    )

    def db():
        with Session(engine) as s:
            yield s

    def auth(_method, route, *, access_token):
        assert (
            route == "user"
        )  # Invitations must never look up an address or send email.
        user = access_token
        gmail = {"alias": "alice+school", "clone": "alice"}.get(user, user)
        return {
            "id": str(identities[user]),
            "email": f"{gmail}@gmail.com",
            "email_confirmed_at": None
            if user == "unverified"
            else "2025-11-01T00:00:00Z",
        }

    app.dependency_overrides[get_db_session] = db
    app.dependency_overrides[get_auth] = lambda: SimpleNamespace(request=auth)
    with TestClient(app) as c:

        def request(method, path, user, body=None):
            return c.request(
                method,
                API + path,
                headers={"Authorization": f"Bearer {user}"},
                json=body,
            )

        yield request
    engine.dispose()


def call(world, method, path, user="teacher", body=None, status=200):
    response = world(method, path, user, body)
    assert response.status_code == status, response.text
    assert response.headers.get("cache-control") == "no-store"
    return response.json() if status != 204 else None


def classroom(world):
    return call(
        world, "POST", "/classrooms", body={"name": "Lop Khoa hoc"}, status=201
    )["id"]


def invite(world, room, user, *, email=None):
    return call(
        world,
        "POST",
        f"/classrooms/{room}/invitations",
        body={"email": email or f"{user}@gmail.com"},
        status=201,
    )


def accept(world, invitation, user):
    return call(
        world, "POST", f"/me/classroom-invitations/{invitation['id']}/accept", user
    )


def item(text, key="A"):
    return {
        "blocks": [{"type": "text", "text": text}],
        "choices": [
            {"id": key, "blocks": [{"type": "text", "text": f"Option {key}"}]}
            for key in ("A", "B")
        ],
        "correct_choice_id": key,
    }


def exam(world, items):
    chapter = call(
        world, "POST", "/exam-chapters", body={"name": "Hinh hoc"}, status=201
    )
    assert (
        call(world, "POST", "/exam-chapters", body={"name": "  HINH  HOC  "}) == chapter
    )
    return call(
        world,
        "POST",
        "/exams",
        body={"title": "Bai 1", "chapter_id": chapter["id"], "items": items},
        status=201,
    )


def assignment_data(source, **changes):
    return {
        "exam_id": source["id"],
        "exam_revision": source["revision"],
        "title": "Bai duoc giao",
        "kind": "quiz",
        "attempt_limit": 1,
        "publish_key": str(uuid4()),
        "due_at": (datetime.now(UTC) + timedelta(hours=2)).isoformat(),
        **changes,
    }


def test_verified_gmail_invitation_revoke_expire_and_owner_scope(world, monkeypatch):
    room = classroom(world)
    path = f"/classrooms/{room}/invitations"
    call(world, "GET", f"/classrooms/{room}", "other_teacher", status=404)
    call(world, "GET", f"/classrooms/{room}", "alice", status=404)
    call(world, "GET", "/me/classroom-invitations", "unverified", status=403)
    first = invite(world, room, "alice", email="  ALICE@GMAIL.COM ")
    assert call(world, "POST", path, body={"email": "alice@gmail.com"}) == first
    assert call(world, "GET", "/me/classroom-invitations", "alias")["total"] == 0
    call(
        world,
        "POST",
        f"/me/classroom-invitations/{first['id']}/accept",
        "alias",
        status=404,
    )
    assert accept(world, first, "alice") == accept(world, first, "alice")
    call(
        world,
        "POST",
        f"/me/classroom-invitations/{first['id']}/accept",
        "clone",
        status=409,
    )
    members = call(world, "GET", f"/classrooms/{room}/members")
    assert members["total"] == 1 and "email" not in members["items"][0]

    second = invite(world, room, "bob")
    assert call(world, "POST", f"{path}/{second['id']}/revoke")["status"] == "revoked"
    call(
        world,
        "POST",
        f"/me/classroom-invitations/{second['id']}/accept",
        "bob",
        status=409,
    )
    third = invite(world, room, "carol")
    later = datetime.fromisoformat(third["expires_at"]) + timedelta(seconds=1)
    monkeypatch.setattr(classes, "now", lambda: later)
    call(
        world,
        "POST",
        f"/me/classroom-invitations/{third['id']}/accept",
        "carol",
        status=409,
    )
    fresh = invite(world, room, "carol")
    assert fresh["id"] != third["id"]
    assert (
        call(
            world, "POST", f"/me/classroom-invitations/{fresh['id']}/decline", "carol"
        )["status"]
        == "declined"
    )
    call(world, "GET", f"/classrooms/{room}", "carol", status=404)


def test_frozen_assignment_grades_server_side_and_keeps_feedback_private(world):
    room = classroom(world)
    for user in ("alice", "bob"):
        accept(world, invite(world, room, user), user)
    source = exam(
        world, [item("First"), item("Second", "B"), item("Third"), item("Draft", None)]
    )
    change = assignment_data(source)
    assign_path = f"/classrooms/{room}/assignments"
    blocked = call(world, "POST", assign_path, body=change, status=409)
    assert blocked == {
        "detail": "missing_answer_keys",
        "missing_exam_item_ids": [source["items"][-1]["id"]],
    }
    change["exam_item_ids"] = [source["items"][i]["id"] for i in (1, 2, 0)]
    a = call(world, "POST", assign_path, body=change, status=201)
    assert call(world, "POST", assign_path, body=change) == a
    call(world, "POST", assign_path, body={**change, "title": "Different"}, status=409)
    accept(world, invite(world, room, "carol"), "carol")
    call(world, "GET", f"/assignments/{a['id']}", "carol", status=404)
    call(world, "GET", f"/assignments/{a['id']}", "other_teacher", status=404)
    call(
        world,
        "PUT",
        f"/exams/{source['id']}",
        body={
            "title": "Reordered",
            "chapter_id": source["chapter_id"],
            "expected_revision": 1,
            "items": [
                {**source["items"][2], **item("Edited source")},
                source["items"][1],
            ],
        },
    )
    starter = f"/assignments/{a['id']}/attempts"
    initial = call(world, "POST", starter, "alice", status=201)
    assert initial["items"][0]["blocks"][0]["text"] == "Second"
    assert initial["items"][1]["blocks"][0]["text"] == "Third"
    assert {i["id"] for i in initial["items"]}.isdisjoint(change["exam_item_ids"])
    assert all(
        "correct_choice_id" not in i and "warnings" not in i for i in initial["items"]
    )
    attempt = f"/attempts/{initial['id']}"
    answers = [
        {"item_id": initial["items"][0]["id"], "choice_id": "B"},
        {"item_id": initial["items"][1]["id"], "choice_id": "B"},
    ]
    revision = call(
        world,
        "PUT",
        attempt + "/answers",
        "alice",
        {"expected_revision": 0, "answers": answers},
    )["revision"]
    assert call(world, "GET", attempt, "alice")["answers"] != []
    call(
        world,
        "PUT",
        attempt + "/answers",
        "alice",
        {"expected_revision": 0, "answers": []},
        status=409,
    )
    call(
        world,
        "POST",
        attempt + "/submit",
        "alice",
        {
            "expected_revision": revision,
            "answers": [{"item_id": str(uuid4()), "choice_id": "A"}],
        },
        status=422,
    )
    submitted = call(
        world,
        "POST",
        attempt + "/submit",
        "alice",
        {"expected_revision": revision, "answers": answers},
    )
    assert submitted["status"] == "submitted" and "summary" not in submitted
    assert (
        call(
            world,
            "POST",
            attempt + "/submit",
            "alice",
            {"expected_revision": revision, "answers": answers[::-1]},
        )
        == submitted
    )
    call(
        world,
        "POST",
        attempt + "/submit",
        "alice",
        {"expected_revision": revision, "answers": []},
        status=409,
    )
    call(world, "GET", attempt + "/result", "alice", status=409)
    call(world, "GET", attempt + "/result", "bob", status=404)
    assert call(world, "GET", "/me/learning-insights", "alice") == {
        "items": [],
        "enough_data": False,
    }

    root = f"/assignments/{a['id']}"
    report = call(world, "GET", root + "/analysis")
    assert (report["recipient_count"], report["submitted_count"]) == (2, 1)
    assert sum(i["unanswered_count"] for i in report["items"]) == 1
    detail = call(world, "GET", root + f"/submissions/{initial['id']}")
    assert detail["items"][0]["correct_choice_id"] == "B"
    assert detail["summary"] == {
        "correct_count": 1,
        "graded_count": 3,
        "wrong_count": 1,
        "unanswered_count": 1,
        "score_percent": 33.33,
    }
    call(
        world,
        "PUT",
        root + f"/submissions/{initial['id']}/feedback",
        body={"feedback_text": "On lai bai mot."},
    )
    call(world, "POST", root + "/publish-results", status=409)
    call(world, "POST", root + "/close")
    call(world, "POST", starter, "bob", status=409)
    published = call(world, "POST", root + "/publish-results")
    assert (
        published["published_count"] == 1
        and call(world, "POST", root + "/publish-results") == published
    )
    assert call(world, "POST", starter, "alice") == submitted
    dropped = call(world, "GET", attempt + "/result", "alice")
    assert (
        dropped["feedback_text"] == "On lai bai mot." and "review_items" not in dropped
    )
    assert call(world, "GET", "/me/learning-insights", "alice") == {
        "items": [],
        "enough_data": False,
    }


def test_time_gate_and_release_policy(world, monkeypatch):
    room = classroom(world)
    accept(world, invite(world, room, "alice"), "alice")
    accept(world, invite(world, room, "bob"), "bob")
    source = exam(world, [item("Closed quiz"), item("Second item"), item("Third item")])
    base = datetime.now(UTC)
    opens = base + timedelta(hours=1)
    due = base + timedelta(hours=2)
    change = assignment_data(
        source,
        opens_at=opens.isoformat(),
        due_at=due.isoformat(),
        answer_visibility="after_close_and_publish",
    )
    a = call(world, "POST", f"/classrooms/{room}/assignments", body=change, status=201)
    start = f"/assignments/{a['id']}/attempts"
    assert (
        call(world, "POST", start, "alice", status=409)["detail"]
        == "assignment_not_open"
    )
    monkeypatch.setattr(assignments, "now", lambda: opens)
    app_a = call(world, "POST", start, "alice", status=201)
    app_b = call(world, "POST", start, "bob", status=201)
    call(
        world,
        "POST",
        f"/attempts/{app_a['id']}/submit",
        "alice",
        {"expected_revision": 0, "answers": []},
    )
    monkeypatch.setattr(assignments, "now", lambda: due)
    monkeypatch.setattr(results, "now", lambda: due)
    bob_url = f"/attempts/{app_b['id']}"
    assert call(world, "GET", bob_url, "bob")["status"] == "expired"
    call(
        world,
        "POST",
        bob_url + "/submit",
        "bob",
        {"expected_revision": 0, "answers": []},
        status=409,
    )
    publish = f"/assignments/{a['id']}/publish-results"
    assert call(world, "POST", publish)["published_count"] == 1
    result = call(world, "GET", f"/attempts/{app_a['id']}/result", "alice")
    assert result["review_items"][0]["correct_choice_id"] == "A"
    insight = call(world, "GET", "/me/learning-insights", "alice")
    assert insight["enough_data"] and insight["items"][0]["needs_review"]
    call(world, "GET", bob_url + "/result", "bob", status=409)


def test_rich_exam_content_and_private_cards(world):
    image = io.BytesIO()
    Image.new("RGB", (3, 3)).save(image, format="PNG")
    encoded = "data:image/png;base64," + base64.b64encode(image.getvalue()).decode()
    q = item("OCR")
    q["blocks"] += [
        {"type": "math", "text": "x^2"},
        {"type": "table", "rows": [["x", "1"]]},
        {"type": "image", "data": encoded},
    ]
    result = exam(world, [q])
    assert [b["type"] for b in result["items"][0]["blocks"]] == [
        "text",
        "math",
        "table",
        "image",
    ]
    assert result["items"][0]["blocks"][-1]["data"] == encoded
    call(world, "GET", f"/exams/{result['id']}", "other_teacher", status=404)
    decks = "/me/flashcard-decks"
    deck = call(world, "POST", decks, "alice", {"name": "Cong thuc"}, status=201)
    path = f"{decks}/{deck['id']}"
    card = call(
        world,
        "POST",
        path + "/cards",
        "alice",
        {"front": "2+2", "back": "4"},
        status=201,
    )
    for other in ("teacher", "bob"):
        assert call(world, "GET", decks, other)["total"] == 0
        call(world, "GET", path + "/cards", other, status=404)
        call(world, "DELETE", path + f"/cards/{card['id']}", other, status=404)
    call(world, "DELETE", path, "alice", status=204)
    assert call(world, "GET", decks, "alice")["total"] == 0


def learner_setup(world):
    room = classroom(world)
    for name in ("alice", "bob"):
        accept(world, invite(world, room, name), name)
    roster = call(world, "GET", f"/classrooms/{room}/members")["items"]
    paths = {
        row[
            "full_name"
        ]: f"/classrooms/{room}/members/{row['student_id']}/learning-insights"
        for row in roster
    }
    return room, paths


def quiz_source(world):
    return exam(
        world,
        [
            item("Tìm đạo hàm của hàm số y = x²."),
            item("Tính tích phân của f."),
            item("Bài đọc không dùng trong phân tích"),
        ],
    )


def send_quiz(world, room, source, title="Private assessment"):
    row = call(
        world,
        "POST",
        f"/classrooms/{room}/assignments",
        body=assignment_data(source, title=title),
        status=201,
    )
    return row["id"]


def respond_to_quiz(world, assignment_id, name, choices, draft=False):
    start = f"/assignments/{assignment_id}/attempts"
    attempt = call(world, "POST", start, name, status=201)
    responses = [
        {"item_id": item["id"], "choice_id": choice}
        for item, choice in zip(attempt["items"], choices, strict=True)
        if choice
    ]
    body = {"expected_revision": 0, "answers": responses}
    if draft:
        call(world, "PUT", f"/attempts/{attempt['id']}/answers", name, body)
    else:
        call(world, "POST", f"/attempts/{attempt['id']}/submit", name, body)


def test_individual_no_evidence_wrong_only_roles_and_class_scope(world, monkeypatch):
    def forbidden(*args):
        pytest.fail("Implicit or unauthorized provider call")

    monkeypatch.setattr(member_insights, "groq_key", forbidden)
    room, paths = learner_setup(world)
    path = paths["alice"]
    assert call(world, "GET", path)["submission_count"] == 0
    assert (
        call(world, "POST", path, body={"use_ai": True})["ai_status"] == "no_evidence"
    )
    for method in ("GET", "POST"):
        body = {"use_ai": True} if method == "POST" else None
        call(world, method, path, "alice", body, status=403)
        call(world, method, path, "other_teacher", body, status=404)
        unknown = f"/classrooms/{room}/members/{uuid4()}/learning-insights"
        call(world, method, unknown, "teacher", body, status=404)
    source = quiz_source(world)
    quiz = send_quiz(world, room, source)
    respond_to_quiz(world, quiz, "alice", ["B", "A", None], draft=True)
    assert call(world, "GET", path)["items"] == []
    respond_to_quiz(world, quiz, "bob", ["A", None, "A"])
    bob = call(world, "GET", paths["bob"])
    assert (bob["graded_count"], bob["unanswered_count"], bob["wrong_count"]) == (
        3,
        1,
        0,
    )
    assert bob["items"] == [] and bob["ai_status"] == "no_evidence"
    other, others = learner_setup(world)
    respond_to_quiz(world, send_quiz(world, other, source), "alice", ["A", "B", None])
    assert call(world, "GET", path)["graded_count"] == 0
    report = call(world, "GET", others["alice"])
    assert report["wrong_count"] == 1 and report["source"] == "local"
    (topic,) = report["items"]
    assert topic["concept"] == "tích phân" and not topic["recurring"]
    assert topic["evidence"] == []
    assert report["correct_count"] == 1 and report["average_score"] == 33.33
    assert report["history"][0]["wrong_count"] == 1
    assert call(world, "POST", others["alice"], body={"use_ai": False}) == report
    for invalid in ({}, {"use_ai": "true"}, {"use_ai": True, "prompt": "No"}):
        call(world, "POST", others["alice"], body=invalid, status=422)


def test_individual_students_isolated_and_recurrence_has_three_examples(world):
    room, paths = learner_setup(world)
    source = quiz_source(world)
    for n in range(4):
        quiz = send_quiz(world, room, source, f"Bài {n + 1}")
        respond_to_quiz(world, quiz, "alice", ["B", "A", None])
        if not n:
            respond_to_quiz(world, quiz, "bob", ["A", "B", "A"])
    report = call(world, "GET", paths["alice"])
    assert report["submission_count"] == 4 and report["graded_count"] == 12
    assert report["wrong_count"] == report["unanswered_count"] == 4
    (topic,) = report["items"]
    assert topic["recurring"] and topic["concept"] == "đạo hàm"
    assert topic["wrong_count"] == 4 and not topic["evidence"]
    assert [entry["title"] for entry in report["history"]] == [
        "Bài 4",
        "Bài 3",
        "Bài 2",
        "Bài 1",
    ]
    assert "selected_choice_id" not in json.dumps(report)
    assert "correct_choice_id" not in json.dumps(report)
    for entry in report["history"]:
        path = (
            f"/assignments/{entry['assignment_id']}/submissions/{entry['attempt_id']}"
        )
        detail = call(world, "GET", path)
        wrong = individual_mistakes(detail)
        assert wrong == [(1, "B", "A")]
    (bob,) = call(world, "GET", paths["bob"])["items"]
    assert bob["concept"] == "tích phân" and not bob["recurring"]


@pytest.mark.parametrize(
    "case", ["valid", "offline", "unbound", "invalid_ref", "quota", "no_key"]
)
def test_individual_only_opt_in_ai_grounded_and_graceful_fallback(
    world, monkeypatch, case
):
    room, paths = learner_setup(world)
    source = quiz_source(world)
    quiz = send_quiz(world, room, source)
    respond_to_quiz(world, quiz, "alice", ["B", "A", None])
    path = paths["alice"]
    requests = []

    def respond(request):
        requests.append(request)
        payload = json.loads(request.content)
        assert payload["response_format"]["json_schema"]["strict"]
        assert "tools" not in payload
        facts = json.loads(payload["messages"][1]["content"])
        assert facts == [
            {
                "ref": 1,
                "question": "Tìm đạo hàm của hàm số y = x².",
                "selected": "Option B",
                "correct": "Option A",
            }
        ]
        if case == "quota":
            return httpx.Response(429, headers={"Retry-After": "10"})
        if case == "offline":
            raise httpx.ConnectError("private")
        selection = {
            "ref": 2 if case == "invalid_ref" else 1,
            "focus": "hoán vị" if case == "unbound" else "đạo hàm",
            "strategy": "steps",
        }
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "finish_reason": "stop",
                        "message": {"content": json.dumps({"items": [selection]})},
                    }
                ]
            },
        )

    async def fake_provider(facts, key):
        return await groq_insights.select_focus(
            facts, key, transport=httpx.MockTransport(respond)
        )

    if case != "no_key":
        monkeypatch.setattr(member_insights, "groq_key", lambda _: "test-key")
    else:
        from app.features.exam_import.provider import ImportFailure

        def disabled(_settings):
            raise ImportFailure("groq_not_configured", 503)

        monkeypatch.setattr(member_insights, "groq_key", disabled)
    monkeypatch.setattr(member_insights, "select_focus", fake_provider)
    local = call(world, "GET", path)
    assert not requests and local["ai_status"] == "not_requested"
    result = call(world, "POST", path, body={"use_ai": True})
    assert len(requests) == int(case != "no_key")
    if case == "valid":
        assert result["source"] == "groq" and result["ai_status"] == "ready"
        assert "từng bước" in result["items"][0]["suggestion"]
        assert result["items"][0]["evidence"] == local["items"][0]["evidence"]
        assert (
            call(world, "POST", path, body={"use_ai": True})["ai_status"] == "limited"
        )
        assert len(requests) == 1
    else:
        assert result["ai_status"] == ("limited" if case == "quota" else "unavailable")
        assert result["source"] == "local" and result["items"] == local["items"]
    assert call(world, "GET", path) == local


def test_individual_suspicious_metadata_skips_model(world, monkeypatch):
    room, paths = learner_setup(world)
    source = exam(
        world, [item("Thông tin riêng user@example.com"), item("Thông tin alice")]
    )
    quiz = call(
        world,
        "POST",
        f"/classrooms/{room}/assignments",
        body=assignment_data(source),
        status=201,
    )
    respond_to_quiz(world, quiz["id"], "alice", ["B", "B"])

    def forbidden(*args):
        pytest.fail("Sensitive question sent to provider")

    monkeypatch.setattr(member_insights, "groq_key", forbidden)
    result = call(world, "POST", paths["alice"], body={"use_ai": True})
    assert result["source"] == "local" and result["ai_status"] == "unavailable"


def individual_mistakes(detail):
    selected = {r["item_id"]: r["choice_id"] for r in detail["answers"]}
    return [
        (item["position"], selected[item["id"]], item["correct_choice_id"])
        for item in detail["items"]
        if item["id"] in selected and selected[item["id"]] != item["correct_choice_id"]
    ]


def test_dashboard_empty_no_data_roles_and_draft_only(world, monkeypatch):
    def forbidden(*args):
        pytest.fail("Dashboard must not call an external provider")

    monkeypatch.setattr(member_insights, "groq_key", forbidden)
    room = classroom(world)
    url = f"/classrooms/{room}/dashboard"
    assert call(world, "GET", url) == {
        "enrolled_count": 0,
        "graded_student_count": 0,
        "submission_count": 0,
        "average_score": None,
        "items": [],
        "topics": [],
    }
    accept(world, invite(world, room, "alice"), "alice")
    call(world, "GET", url, "alice", status=403)
    call(world, "GET", url, "other_teacher", status=404)
    call(world, "GET", f"/classrooms/{uuid4()}/dashboard", status=404)
    quiz = send_quiz(world, room, quiz_source(world))
    respond_to_quiz(world, quiz, "alice", ["B", "B", "B"], draft=True)
    report = call(world, "GET", url)
    assert report["enrolled_count"] == 1 and report["graded_student_count"] == 0
    assert report["submission_count"] == 0 and report["average_score"] is None
    assert (
        report["items"][0]["topics"] == []
        and report["items"][0]["average_score"] is None
    )
    assert report["topics"] == []


def test_dashboard_means_exclude_missing_keep_real_zero_and_rank_unique_students(world):
    room, paths = learner_setup(world)
    accept(world, invite(world, room, "carol"), "carol")
    source = quiz_source(world)
    first = send_quiz(world, room, source, "Lần một")
    second = send_quiz(world, room, source, "Lần hai")
    respond_to_quiz(world, first, "alice", ["B", "B", None])
    respond_to_quiz(world, second, "alice", ["A", "A", "A"])
    respond_to_quiz(world, first, "bob", ["B", "A", "A"])
    respond_to_quiz(world, second, "bob", ["B", "B", "B"], draft=True)
    # Same teacher and student, separate classroom: these grades must never mix.
    other, _ = learner_setup(world)
    respond_to_quiz(world, send_quiz(world, other, source), "alice", ["A", "B", "A"])
    data = call(world, "GET", f"/classrooms/{room}/dashboard")
    assert (
        data["enrolled_count"],
        data["graded_student_count"],
        data["submission_count"],
    ) == (3, 2, 3)
    assert data["average_score"] == 55.56  # (0 + 100 + 66.67) / 3
    assert [
        (i["full_name"], i["submission_count"], i["average_score"])
        for i in data["items"]
    ] == [
        ("alice", 2, 50.0),
        ("bob", 1, 66.67),
        ("carol", 0, None),
    ]
    assert [
        (t["concept"], t["student_count"], t["wrong_count"]) for t in data["topics"]
    ] == [("đạo hàm", 2, 2), ("tích phân", 1, 1)]
    assert data["items"][2]["topics"] == []
    assert "correct_choice_id" not in json.dumps(data) and "questions" not in str(data)
    alice = call(world, "GET", paths["alice"])
    assert alice["average_score"] == 50.0
    assert [i["title"] for i in alice["history"]] == ["Lần hai", "Lần một"]
    assert all(i["kind"] == "quiz" and i["submitted_at"] for i in alice["history"])
    assert (
        alice["correct_count"],
        alice["wrong_count"],
        alice["unanswered_count"],
    ) == (3, 2, 1)
    assert alice["history"][1]["score_percent"] == 0.0
    assert all(not topic["evidence"] for topic in alice["items"])
    assert "Tìm đạo hàm" not in str(alice) and "Option A" not in str(alice)
    assert "phương án A" not in str(alice) and "câu 1" not in str(alice)
    a2, a1 = alice["history"]
    url = f"/assignments/{first}/submissions/{a1['attempt_id']}"
    assert individual_mistakes(call(world, "GET", url)) == [
        (1, "B", "A"),
        (2, "B", "A"),
    ]
    call(world, "GET", url, "other_teacher", status=404)
    call(world, "GET", url, "bob", status=403)
    call(
        world, "GET", f"/assignments/{first}/submissions/{a2['attempt_id']}", status=404
    )
    latest = call(world, "GET", f"/assignments/{second}/submissions/{a2['attempt_id']}")
    assert individual_mistakes(latest) == []


def test_dashboard_repeated_wrong_answers_are_not_unique_students(world):
    room, _ = learner_setup(world)
    source = quiz_source(world)
    for n in range(3):
        quiz = send_quiz(world, room, source)
        respond_to_quiz(world, quiz, "bob", ["B", "B" if n == 0 else "A", None])
        if n == 0:
            respond_to_quiz(world, quiz, "alice", ["A", "B", "A"])
    report = call(world, "GET", f"/classrooms/{room}/dashboard")
    assert [
        (r["concept"], r["student_count"], r["wrong_count"]) for r in report["topics"]
    ] == [("tích phân", 2, 2), ("đạo hàm", 1, 3)]
    bob = report["items"][1]
    assert bob["topics"][0]["concept"] == "đạo hàm"
    assert bob["topics"][0]["recurring"] and bob["topics"][0]["wrong_count"] == 3
