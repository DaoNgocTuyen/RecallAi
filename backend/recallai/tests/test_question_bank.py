from types import SimpleNamespace
from uuid import uuid4

import pytest
import sqlalchemy as sa
from fastapi.testclient import TestClient
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.core.config import Settings
from app.database.session import get_db_session
from app.features.accounts.router import get_auth
from app.features.question_bank.models import BankQuestion
from app.main import create_app

URL = "/api/v1/question-bank"


@pytest.fixture
def client():
    engine = sa.create_engine(
        "sqlite://",
        poolclass=StaticPool,
        connect_args={"check_same_thread": False},
        execution_options={"schema_translate_map": {"recallai": None}},
    )
    ids = {name: uuid4() for name in ("alice", "bob")}
    with engine.begin() as conn:
        conn.exec_driver_sql(
            "CREATE TABLE users(id CHAR(32) PRIMARY KEY, full_name TEXT, preferred_workspace TEXT, workspace_selected_at DATETIME, created_at DATETIME, updated_at DATETIME)"
        )
        for name, uid in ids.items():
            conn.exec_driver_sql(
                "INSERT INTO users(id,full_name,workspace_selected_at) VALUES (?,?,CURRENT_TIMESTAMP)",
                (uid.hex, name),
            )
    BankQuestion.__table__.create(engine)
    app = create_app(Settings(_env_file=None))

    def session():
        with Session(engine) as db:
            yield db

    app.dependency_overrides[get_db_session] = session
    app.dependency_overrides[get_auth] = lambda: SimpleNamespace(
        request=lambda *args, access_token: {"id": str(ids[access_token])}
    )
    with TestClient(app) as c:
        yield c
    engine.dispose()


def item(text="Diện tích hình tròn?", answer="A"):
    return {
        "source": "Toán.pdf",
        "topic": "Hình học",
        "question": {
            "blocks": [{"type": "text", "text": text}, {"type": "math", "text": "r=2"}],
            "choices": [
                {"id": k, "blocks": [{"type": "text", "text": v}]}
                for k, v in zip("AB", ["4π", "2π"], strict=True)
            ],
            "correct_choice_id": answer,
        },
    }


def test_private_import_search_edit_and_delete(client):
    assert client.get(URL).status_code == 401
    client.headers["Authorization"] = "Bearer alice"
    assert client.post(
        URL, json={"items": [item(), item(), item("Khác", None)]}
    ).json() == {"added": 2, "duplicates": 1}
    assert client.get(URL, params={"answered": False}).json()["total"] == 1
    page = client.get(URL, params={"q": "DIỆN TÍCH"}).json()
    assert page["total"] == 1
    path = URL + "/" + page["items"][0]["id"]
    assert client.get(path).json()["question"]["blocks"][1]["text"] == "r=2"
    client.headers["Authorization"] = "Bearer bob"
    assert client.get(URL).json()["total"] == 0
    assert client.get(path).status_code == 404
    assert client.put(path, json=item()).status_code == 404
    assert client.delete(path).status_code == 404
    assert client.post(URL, json={"items": [item()]}).json()["added"] == 1
    client.headers["Authorization"] = "Bearer alice"
    assert client.put(path, json=item("Khác", None)).status_code == 409
    assert (
        client.put(path, json=item("Mới", "B")).json()["question"]["correct_choice_id"]
        == "B"
    )
    assert client.delete(path).status_code == 204
    assert client.get(URL).json()["total"] == 1


def test_reject_invalid_batch_before_any_write(client):
    client.headers["Authorization"] = "Bearer alice"
    assert (
        client.post(URL, json={"items": [item(), item(answer="F")]}).status_code == 422
    )
    assert client.get(URL).json()["total"] == 0
