"""Bounded async Datalab Convert adapter. Never expose upstream errors or keys."""

import asyncio
import time
from urllib.parse import urlparse

import httpx

from app.core.config import Settings

CONVERT_URL = "https://www.datalab.to/api/v1/convert"


class ImportFailure(Exception):
    def __init__(self, code: str, status: int = 422):
        self.code, self.status = code, status
        super().__init__(code)


def check_response(response: httpx.Response) -> dict:
    if response.status_code in {401, 403}:
        raise ImportFailure("datalab_configuration", 503)
    if response.status_code in {402, 429}:
        raise ImportFailure("datalab_limit", 429)
    if response.is_error:
        raise ImportFailure("datalab_unavailable", 502)
    try:
        result = response.json()
    except ValueError:
        raise ImportFailure("datalab_invalid_response", 502) from None
    if not isinstance(result, dict):
        raise ImportFailure("datalab_invalid_response", 502)
    if result.get("success") is False:
        raise ImportFailure("datalab_conversion_failed")
    return result


async def convert_document(
    content: bytes,
    extension: str,
    mime: str,
    settings: Settings,
    *,
    transport: httpx.AsyncBaseTransport | None = None,
) -> dict:
    if not settings.datalab_api_key:
        raise ImportFailure("datalab_not_configured", 503)
    deadline = time.monotonic() + settings.datalab_timeout_seconds
    headers = {"X-API-Key": settings.datalab_api_key.get_secret_value()}
    try:
        # asyncio.timeout bounds submit + all polls, not just each HTTP request.
        async with asyncio.timeout(settings.datalab_timeout_seconds):
            async with httpx.AsyncClient(
                headers=headers,
                timeout=45,
                transport=transport,
            ) as client:
                submitted = check_response(
                    await client.post(
                        CONVERT_URL,
                        files={"file": (f"exam.{extension}", content, mime)},
                        data={
                            "output_format": "markdown,json",
                            "mode": settings.datalab_mode,
                            "max_pages": str(settings.datalab_max_pages),
                            "paginate": "true",
                            "disable_image_extraction": "false",
                            "disable_image_captions": "true",
                        },
                    )
                )
                check_url = submitted.get("request_check_url", "")
                parsed = urlparse(check_url)
                if (
                    parsed.scheme != "https"
                    or parsed.netloc not in {"www.datalab.to", "api.datalab.to"}
                    or not parsed.path.startswith("/api/v1/")
                ):
                    raise ImportFailure("datalab_invalid_response", 502)
                while time.monotonic() < deadline:
                    result = check_response(await client.get(check_url))
                    if result.get("status") == "complete":
                        return result
                    if result.get("status") in {"failed", "error"}:
                        raise ImportFailure("datalab_conversion_failed")
                    await asyncio.sleep(2)
    except (TimeoutError, httpx.TimeoutException):
        raise ImportFailure("datalab_timeout", 504) from None
    except httpx.RequestError:
        raise ImportFailure("datalab_unavailable", 502) from None
    raise ImportFailure("datalab_timeout", 504)
