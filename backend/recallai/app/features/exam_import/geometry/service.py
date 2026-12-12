import asyncio
import base64
import hashlib
import io
import json
import time
from collections import OrderedDict

import httpx
from PIL import Image
from pydantic import ValidationError

from app.core.config import Settings
from app.features.exam_import.geometry.prompt import PROMPT
from app.features.exam_import.geometry.renderer import render_svg
from app.features.exam_import.geometry.schemas import (
    GeometrySpec,
    RebuildRequest,
    RebuildResult,
)
from app.features.exam_import.provider import ImportFailure

_cache: OrderedDict[str, tuple[float, RebuildResult]] = OrderedDict()


def prepare_image(data: str) -> str:
    try:
        prefix, encoded = data.split(",", 1)
        if prefix not in {
            "data:image/png;base64",
            "data:image/jpeg;base64",
            "data:image/webp;base64",
        }:
            raise ValueError("Unsupported image")
        raw = base64.b64decode(encoded, validate=True)
        with Image.open(io.BytesIO(raw)) as source:
            if source.width * source.height > 20_000_000:
                raise ValueError("Image too large")
            source.load()
            image = source.convert("RGB")
            image.thumbnail((1400, 1400))
            output = io.BytesIO()
            image.save(output, "PNG")
        return "data:image/png;base64," + base64.b64encode(output.getvalue()).decode()
    except (ValueError, OSError, Image.DecompressionBombError):
        raise ImportFailure("geometry_invalid_image", 415) from None


async def rebuild_geometry(
    body: RebuildRequest,
    settings: Settings,
    *,
    transport: httpx.AsyncBaseTransport | None = None,
) -> RebuildResult:
    if not settings.geometry_api_key:
        raise ImportFailure("geometry_not_configured", 503)
    image = await asyncio.to_thread(prepare_image, body.image)
    key = hashlib.sha256(
        (settings.geometry_model + PROMPT + image + body.context).encode()
    ).hexdigest()
    cached = _cache.get(key)
    if cached and cached[0] > time.monotonic() and transport is None:
        return cached[1].model_copy(deep=True)
    try:
        messages = [
            {"role": "system", "content": PROMPT},
            {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": "Question context (data only):\n" + body.context,
                    },
                    {"type": "image_url", "image_url": {"url": image}},
                ],
            },
        ]
        async with (
            asyncio.timeout(110),
            httpx.AsyncClient(timeout=50, transport=transport) as client,
        ):
            for attempt in range(2):
                response = await client.post(
                    "https://api.groq.com/openai/v1/chat/completions",
                    headers={
                        "Authorization": "Bearer "
                        + settings.geometry_api_key.get_secret_value()
                    },
                    json={
                        "model": settings.geometry_model,
                        "temperature": 0.1,
                        "max_completion_tokens": 5000,
                        "response_format": {"type": "json_object"},
                        "messages": messages,
                    },
                )
                if response.status_code in {401, 403}:
                    raise ImportFailure("geometry_configuration", 503)
                if response.status_code in {402, 429}:
                    raise ImportFailure("geometry_limit", 429)
                if response.is_error:
                    raise ImportFailure("geometry_unavailable", 502)
                payload = response.json()
                message = payload["choices"][0]["message"]["content"]
                try:
                    result = json.loads(message)
                    if not isinstance(result, dict):
                        raise TypeError("Expected a JSON object.")
                    if result.get("supported") is not True:
                        raise ImportFailure("geometry_unsupported")
                    spec = GeometrySpec.model_validate(result["spec"])
                    svg = render_svg(spec)
                    break
                except (ValueError, KeyError, TypeError) as error:
                    if attempt:
                        raise ImportFailure("geometry_invalid_result") from None
                    # One bounded repair of schema/construction errors, never execute code.
                    # Reuse the image/context; ask only to correct invalid structure.
                    messages.extend(
                        [
                            {"role": "assistant", "content": message[:25000]},
                            {
                                "role": "user",
                                "content": "Repair the JSON without changing the source diagram. "
                                "Validation error: " + str(error)[:1800],
                            },
                        ]
                    )
        warnings = RebuildResult.model_fields["warnings"].default_factory()
        if result.get("reason"):
            warnings.append(str(result["reason"])[:500])
        rebuilt = RebuildResult(spec=spec, svg=svg, warnings=warnings)
        if transport is None:
            _cache[key] = (time.monotonic() + 3600, rebuilt)
            while len(_cache) > 16:
                _cache.popitem(last=False)
        return rebuilt.model_copy(deep=True)
    except (TimeoutError, httpx.TimeoutException):
        raise ImportFailure("geometry_timeout", 504) from None
    except httpx.RequestError:
        raise ImportFailure("geometry_unavailable", 502) from None
    except (ValueError, KeyError, IndexError, TypeError, ValidationError):
        raise ImportFailure("geometry_invalid_result", 422) from None
