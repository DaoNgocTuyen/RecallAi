import json
from types import SimpleNamespace

import httpx
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.database.session import get_db_session
from app.features.accounts.router import get_auth
from app.integrations.supabase_auth import SupabaseAuth
from app.main import create_app


def test_login_uses_verified_identity_and_creates_profile():
    user_id = "d7916f0d-ab9c-4b53-8b9f-6aea0f32fa94"

    def provider(request):
        assert request.url.path == "/auth/v1/token"
        assert request.url.params["grant_type"] == "password"
        assert json.loads(request.content)["password"] == "example-password"
        return httpx.Response(200, json={
            "access_token": "provider-token",
            "user": {
                "id": user_id,
                "email": "student@example.com",
                "user_metadata": {"full_name": "Signup Name"},
            },
        })

    statements = []
    commits = []
    db = SimpleNamespace(
        execute=statements.append,
        get=lambda *_: SimpleNamespace(full_name="Saved Name", workspace_selected_at=None),
        commit=lambda: commits.append(True),
    )
    app = create_app(Settings())
    app.dependency_overrides[get_db_session] = lambda: db

    with httpx.Client(
        base_url="https://example.com/auth/v1/",
        transport=httpx.MockTransport(provider),
    ) as upstream, TestClient(app) as client:
        app.dependency_overrides[get_auth] = lambda: SupabaseAuth(upstream)
        response = client.post("/api/v1/auth/login", json={
            "email": "student@example.com", "password": "example-password",
        })

    assert response.status_code == 200
    assert response.headers["Cache-Control"] == "no-store"
    assert response.json()["full_name"] == "Saved Name"
    assert response.json()["workspace"] is None
    assert str(statements[0].compile().params["id"]) == user_id
    assert commits == [True]


def test_google_login_exchanges_token_and_uses_verified_profile():
    client_id = "recallai-test.apps.googleusercontent.com"
    user_id = "d7916f0d-ab9c-4b53-8b9f-6aea0f32fa94"
    nonce = "a" * 64

    def provider(request):
        assert request.url.path == "/auth/v1/token"
        assert request.url.params["grant_type"] == "id_token"
        assert json.loads(request.content) == {
            "provider": "google",
            "id_token": "test-google-id-token",
            "nonce": nonce,
        }
        return httpx.Response(200, json={
            "access_token": "provider-token",
            "user": {
                "id": user_id,
                "email": "student@example.com",
                "user_metadata": {"full_name": "Google Student"},
            },
        })

    statements = []
    db = SimpleNamespace(
        execute=statements.append,
        get=lambda *_: SimpleNamespace(
            full_name="Google Student",
            preferred_workspace="teacher",
            workspace_selected_at=True,
        ),
        commit=lambda: None,
    )
    app = create_app(Settings(google_web_client_id=client_id))
    app.dependency_overrides[get_db_session] = lambda: db
    with httpx.Client(
        base_url="https://example.com/auth/v1/",
        transport=httpx.MockTransport(provider),
    ) as upstream, TestClient(app) as client:
        app.dependency_overrides[get_auth] = lambda: SupabaseAuth(upstream)
        config = client.get("/api/v1/auth/google/config")
        login = client.post("/api/v1/auth/google", json={
            "id_token": "test-google-id-token", "nonce": nonce,
        })

    assert config.status_code == 200
    assert config.json() == {"web_client_id": client_id}
    assert login.status_code == 200
    assert login.headers["Cache-Control"] == "no-store"
    assert login.json()["user_id"] == user_id
    assert login.json()["workspace"] == "teacher"
    insert_values = statements[0].compile().params
    assert str(insert_values["id"]) == user_id
    assert insert_values["full_name"] == "Google Student"


def test_workspace_is_saved_once_for_the_verified_account():
    user_id = "d7916f0d-ab9c-4b53-8b9f-6aea0f32fa94"
    saved = None
    commits = []

    def provider(request):
        assert request.method == "GET"
        assert request.url.path == "/auth/v1/user"
        if request.headers["Authorization"] != "Bearer valid-token":
            return httpx.Response(401)
        return httpx.Response(200, json={"id": user_id})

    def scalar(statement):
        nonlocal saved
        compiled = statement.compile()
        assert user_id in [str(value) for value in compiled.params.values()]
        if statement.is_update:
            assert "workspace_selected_at IS NULL" in str(compiled)
            if saved is None:
                saved = compiled.params["preferred_workspace"]
                return saved
            return None
        return saved

    db = SimpleNamespace(scalar=scalar, commit=lambda: commits.append(True))
    app = create_app(Settings())
    app.dependency_overrides[get_db_session] = lambda: db
    with httpx.Client(
        base_url="https://example.com/auth/v1/",
        transport=httpx.MockTransport(provider),
    ) as upstream, TestClient(app) as client:
        app.dependency_overrides[get_auth] = lambda: SupabaseAuth(upstream)
        path = "/api/v1/auth/workspace"
        assert client.post(path, json={"workspace": "teacher"}).status_code == 401
        invalid = client.post(
            path,
            headers={"Authorization": "Bearer invalid-token"},
            json={"workspace": "teacher"},
        )
        assert invalid.status_code == 401
        assert saved is None
        headers = {"Authorization": "Bearer valid-token"}
        first = client.post(path, headers=headers, json={"workspace": "teacher"})
        retry = client.post(path, headers=headers, json={"workspace": "student"})

    assert first.status_code == retry.status_code == 200
    assert first.json() == retry.json() == {"workspace": "teacher"}
    assert first.headers["Cache-Control"] == "no-store"
    assert commits == [True, True]


def test_google_config_requires_a_web_client_id():
    app = create_app(Settings(google_web_client_id=None))
    app.dependency_overrides[get_auth] = lambda: None
    with TestClient(app) as client:
        config = client.get("/api/v1/auth/google/config")

    assert config.status_code == 503
    assert config.json() == {"detail": "google_not_configured"}


def test_pending_registration_does_not_create_profile():
    def provider(request):
        assert request.url.path == "/auth/v1/signup"
        assert json.loads(request.content)["data"] == {"full_name": "Student"}
        return httpx.Response(200, json={"id": "pending-user"})

    app = create_app(Settings())
    app.dependency_overrides[get_db_session] = lambda: None
    with httpx.Client(
        base_url="https://example.com/auth/v1/",
        transport=httpx.MockTransport(provider),
    ) as upstream, TestClient(app) as client:
        app.dependency_overrides[get_auth] = lambda: SupabaseAuth(upstream)
        response = client.post("/api/v1/auth/register", json={
            "email": "student@example.com", "password": "example-password", "full_name": "Student",
        })

    assert response.status_code == 200
    assert response.json() == {"session": None}


def test_recovery_is_generic_and_password_update_uses_recovery_token():
    requests = []

    def provider(request):
        requests.append(request)
        if request.url.path.endswith("/recover"):
            return httpx.Response(404, json={"error_code": "user_not_found"})
        if request.url.path.endswith("/verify"):
            return httpx.Response(200, json={"access_token": "recovery-token"})
        return httpx.Response(200, json={"id": "updated-user"})

    app = create_app(Settings())
    with httpx.Client(
        base_url="https://example.com/auth/v1/",
        transport=httpx.MockTransport(provider),
    ) as upstream, TestClient(app) as client:
        app.dependency_overrides[get_auth] = lambda: SupabaseAuth(upstream)
        recover = client.post("/api/v1/auth/forgot-password", json={"email": "student@example.com"})
        verify = client.post("/api/v1/auth/verify-recovery", json={
            "email": "student@example.com", "code": "123456",
        })
        reset = client.post("/api/v1/auth/reset-password", json={
            **verify.json(), "password": "new-example-password",
        })

    assert recover.status_code == 202
    assert verify.headers["Cache-Control"] == "no-store"
    assert json.loads(requests[1].content)["type"] == "recovery"
    assert requests[2].method == "PUT"
    assert requests[2].headers["Authorization"] == "Bearer recovery-token"
    assert reset.status_code == 204


def test_validation_does_not_echo_passwords():
    app = create_app(Settings())
    app.dependency_overrides[get_auth] = lambda: None
    app.dependency_overrides[get_db_session] = lambda: None
    with TestClient(app) as client:
        response = client.post("/api/v1/auth/register", json={
            "email": "invalid", "password": "s3!", "full_name": "Student",
        })

    assert response.status_code == 422
    assert response.json() == {"detail": "invalid_auth_input"}
