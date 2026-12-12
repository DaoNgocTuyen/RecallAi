import asyncio
import base64
import io
import json

import httpx
import pytest
from fastapi.testclient import TestClient
from PIL import Image
from pydantic import ValidationError

from app.core.config import Settings
from app.features.exam_import.geometry import router as geometry_router
from app.features.exam_import.geometry.renderer import render_svg, resolved_points
from app.features.exam_import.geometry.schemas import (
    GeometrySpec,
    RebuildRequest,
    RebuildResult,
)
from app.features.exam_import.geometry.service import prepare_image, rebuild_geometry
from app.features.exam_import.provider import ImportFailure
from app.main import create_app


def spec_data():
    return {
        "description": "A triangle with a perpendicular projection",
        "points": [
            {"id": "A", "x": 100, "y": 700},
            {"id": "B", "x": 700, "y": 700},
            {"id": "C", "x": 300, "y": 100},
            {"id": "H", "x": 10, "y": 10},
        ],
        "segments": [
            {"start": "A", "end": "B"},
            {"start": "B", "end": "C"},
            {"start": "C", "end": "A"},
            {"start": "C", "end": "H", "dashed": True},
        ],
        "labels": [{"point": "C", "text": "C"}],
        "constructions": [
            {"kind": "projection", "target": "H", "a": "A", "b": "B", "c": "C"}
        ],
    }


def image_uri():
    output = io.BytesIO()
    Image.new("RGB", (100, 100), "white").save(output, "PNG")
    return "data:image/png;base64," + base64.b64encode(output.getvalue()).decode()


def test_projection_uses_geometry_not_model_guessed_coordinates():
    spec = GeometrySpec.model_validate(spec_data())
    assert resolved_points(spec)["H"] == (300, 700)
    svg = render_svg(spec)
    assert "stroke-dasharray=" in svg
    assert "<image" not in svg
    assert "base64" not in svg
    assert 'x2="300" y2="700"' in svg


def test_ellipse_back_half_and_escaped_labels():
    data = spec_data()
    data["ellipses"] = [{"center": "H", "rx": 150, "ry": 40, "upper_dashed": True}]
    data["labels"] = [{"point": "C", "text": "<script> & O\u2032"}]
    svg = render_svg(GeometrySpec.model_validate(data))
    assert 'A 150 40 0 0 1 450 700" stroke-dasharray=' in svg
    assert "&lt;script&gt; &amp; O\u2032" in svg
    assert "<script>" not in svg


def test_unknown_points_invalid_numbers_and_raw_svg_are_rejected():
    data = spec_data()
    data["segments"][0]["end"] = "missing"
    with pytest.raises(ValidationError):
        GeometrySpec.model_validate(data)
    data = spec_data()
    data["points"][0]["x"] = float("nan")
    with pytest.raises(ValidationError):
        GeometrySpec.model_validate(data)
    data = spec_data()
    data["svg"] = '<svg><image href="evil"/></svg>'
    with pytest.raises(ValidationError):
        GeometrySpec.model_validate(data)


def test_cycles_and_parallel_intersections_are_not_rendered():
    data = spec_data()
    data["constructions"] = [
        {"kind": "midpoint", "target": "A", "a": "H", "b": "B"},
        {"kind": "midpoint", "target": "H", "a": "A", "b": "B"},
    ]
    with pytest.raises(ValueError, match="Cyclic"):
        render_svg(GeometrySpec.model_validate(data))
    data["constructions"] = [
        {"kind": "intersection", "target": "H", "a": "A", "b": "B", "c": "A", "d": "B"}
    ]
    with pytest.raises(ValueError, match="parallel"):
        render_svg(GeometrySpec.model_validate(data))


def test_image_preparation_does_not_accept_urls_or_svg():
    assert prepare_image(image_uri()).startswith("data:image/png;base64,")
    for source in [
        "https://example.com/figure.png",
        "data:image/svg+xml;base64,PHN2Zz4=",
    ]:
        with pytest.raises(ImportFailure, match="geometry_invalid_image"):
            prepare_image(source)


def test_vision_adapter_returns_spec_and_deterministic_svg():
    def upstream(request):
        payload = json.loads(request.content)
        assert payload["response_format"]["type"] == "json_object"
        assert payload["messages"][1]["content"][1]["type"] == "image_url"
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "message": {
                            "content": json.dumps(
                                {
                                    "supported": True,
                                    "reason": "",
                                    "spec": spec_data(),
                                }
                            )
                        }
                    }
                ]
            },
        )

    result = asyncio.run(
        rebuild_geometry(
            RebuildRequest(image=image_uri()),
            Settings(geometry_api_key="fake-key"),
            transport=httpx.MockTransport(upstream),
        )
    )
    assert result.svg == render_svg(result.spec)
    assert result.warnings


@pytest.mark.parametrize("repaired", [True, False])
def test_invalid_geometry_has_only_one_bounded_repair(repaired):
    calls = []

    def upstream(request):
        payload = json.loads(request.content)
        calls.append(payload)
        content = '{"supported":true,"spec":{}}'
        if len(calls) == 2:
            assert "Validation error:" in payload["messages"][-1]["content"]
            if repaired:
                content = json.dumps({"supported": True, "spec": spec_data()})
        return httpx.Response(
            200, json={"choices": [{"message": {"content": content}}]}
        )

    async def run():
        return await rebuild_geometry(
            RebuildRequest(image=image_uri()),
            Settings(geometry_api_key="fake-key"),
            transport=httpx.MockTransport(upstream),
        )

    if repaired:
        assert asyncio.run(run()).svg.startswith("<svg")
    else:
        with pytest.raises(ImportFailure, match="geometry_invalid_result"):
            asyncio.run(run())
    assert len(calls) == 2


def test_unsupported_is_explicit_and_keeps_original_with_client():
    def upstream(request):
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "message": {
                            "content": '{"supported":false,"reason":"photograph","spec":null}'
                        }
                    }
                ]
            },
        )

    with pytest.raises(ImportFailure, match="geometry_unsupported"):
        asyncio.run(
            rebuild_geometry(
                RebuildRequest(image=image_uri()),
                Settings(geometry_api_key="fake-key"),
                transport=httpx.MockTransport(upstream),
            )
        )


def test_geometry_endpoints_and_manual_render_do_not_need_a_provider(monkeypatch):
    calls = []

    async def fake_rebuild(body, settings):
        calls.append(body.context)
        spec = GeometrySpec.model_validate(spec_data())
        return RebuildResult(spec=spec, svg=render_svg(spec))

    monkeypatch.setattr(geometry_router, "rebuild_geometry", fake_rebuild)
    with TestClient(create_app(Settings(geometry_api_key=None))) as client:
        response = client.post("/api/v1/exam-import/geometry/render", json=spec_data())
        assert response.status_code == 200
        assert response.json()["provider"] == "manual"
        assert not calls
        response = client.post(
            "/api/v1/exam-import/geometry/rebuild",
            json={"image": image_uri(), "context": "Triangle ABC"},
        )
        assert response.status_code == 200
        assert response.headers["cache-control"] == "no-store"
        assert calls == ["Triangle ABC"]
        data = spec_data()
        data["segments"][0]["end"] = "unknown"
        assert (
            client.post("/api/v1/exam-import/geometry/render", json=data).status_code
            == 422
        )
