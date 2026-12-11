from typing import Any

import httpx


class SupabaseAuth:
    """Call Supabase Auth with the project's publishable key."""

    def __init__(self, client: httpx.Client) -> None:
        self.client = client

    def request(
        self,
        method: str,
        path: str,
        *,
        data: dict[str, Any] | None = None,
        access_token: str | None = None,
    ) -> dict[str, Any]:
        headers = {"Authorization": f"Bearer {access_token}"} if access_token else None
        try:
            response = self.client.request(method, path, json=data, headers=headers)
        except httpx.RequestError:
            raise AuthProviderError(503) from None

        if response.is_error:
            try:
                payload = response.json()
                code = payload.get("error_code") or payload.get("code")
            except (ValueError, AttributeError):
                code = None
            raise AuthProviderError(response.status_code, code)
        if not response.content:
            return {}
        try:
            payload = response.json()
        except ValueError:
            raise AuthProviderError(502) from None
        if not isinstance(payload, dict):
            raise AuthProviderError(502)
        return payload


class AuthProviderError(Exception):
    def __init__(self, status: int, code: str | None = None) -> None:
        self.status = status
        self.code = code
        super().__init__(status)
