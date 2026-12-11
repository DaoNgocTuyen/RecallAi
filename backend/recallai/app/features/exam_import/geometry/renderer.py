"""Draw only allowed primitives from validated JSON. No model-generated SVG/code."""

import math
from html import escape

from app.features.exam_import.geometry.schemas import GeometrySpec


def resolved_points(spec: GeometrySpec) -> dict[str, tuple[float, float]]:
    points = {p.id: (p.x, p.y) for p in spec.points}
    pending = {c.target: c for c in spec.constructions}
    if len(pending) != len(spec.constructions):
        raise ValueError("A point has multiple constructions.")
    visiting, done = set(), set()

    def resolve(name):
        if name in done or name not in pending:
            return points[name]
        if name in visiting:
            raise ValueError("Cyclic geometric construction.")
        visiting.add(name)
        construction = pending[name]
        ax, ay = resolve(construction.a)
        bx, by = resolve(construction.b)
        if construction.kind in {"along", "midpoint"}:
            t = construction.ratio if construction.kind == "along" else 0.5
            point = (ax + (bx - ax) * t, ay + (by - ay) * t)
        elif construction.kind == "projection":
            cx, cy = resolve(construction.c)
            denominator = (bx - ax) ** 2 + (by - ay) ** 2
            if denominator < 1e-8:
                raise ValueError("Projection line is degenerate.")
            t = ((cx - ax) * (bx - ax) + (cy - ay) * (by - ay)) / denominator
            point = (ax + t * (bx - ax), ay + t * (by - ay))
        else:
            cx, cy = resolve(construction.c)
            dx, dy = resolve(construction.d)
            denominator = (ax - bx) * (cy - dy) - (ay - by) * (cx - dx)
            if abs(denominator) < 1e-8:
                raise ValueError("Intersection lines are parallel.")
            first, second = ax * by - ay * bx, cx * dy - cy * dx
            point = (
                (first * (cx - dx) - (ax - bx) * second) / denominator,
                (first * (cy - dy) - (ay - by) * second) / denominator,
            )
        if any(not math.isfinite(v) or not 0 <= v <= 1000 for v in point):
            raise ValueError("Constructed point falls outside drawing coordinates.")
        points[name] = point
        visiting.remove(name)
        done.add(name)
        return point

    for name in pending:
        resolve(name)
    return points


def render_svg(spec: GeometrySpec) -> str:
    points = resolved_points(spec)
    # Tight bounds include ellipse extents and text, so tall drawings don't become tiny.
    xs, ys = [p[0] for p in points.values()], [p[1] for p in points.values()]
    for ellipse in spec.ellipses:
        x, y = points[ellipse.center]
        if (
            x - ellipse.rx < 0
            or x + ellipse.rx > 1000
            or y - ellipse.ry < 0
            or y + ellipse.ry > 1000
        ):
            raise ValueError("Ellipse falls outside the drawing.")
        xs.extend([x - ellipse.rx, x + ellipse.rx])
        ys.extend([y - ellipse.ry, y + ellipse.ry])
    for label in spec.labels:
        x, y = points[label.point]
        xs.extend(
            [x + label.dx - 15 * len(label.text), x + label.dx + 15 * len(label.text)]
        )
        ys.extend([y + label.dy - 35, y + label.dy + 15])
    left, top = min(xs) - 25, min(ys) - 25
    width, height = max(xs) - left + 25, max(ys) - top + 25
    out = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{left:g} {top:g} {width:g} {height:g}">',
        f"<title>{escape(spec.description)}</title>",
        '<g fill="none" stroke="#17332d" stroke-width="3" stroke-linecap="round" stroke-linejoin="round">',
    ]
    for ellipse in spec.ellipses:
        cx, cy = points[ellipse.center]
        for sweep, dashed in [(1, ellipse.upper_dashed), (0, ellipse.lower_dashed)]:
            dash = ' stroke-dasharray="9 8"' if dashed else ""
            out.append(
                f'<path d="M {cx - ellipse.rx:g} {cy:g} A {ellipse.rx:g} {ellipse.ry:g} 0 0 {sweep} {cx + ellipse.rx:g} {cy:g}"{dash}/>'
            )
    for segment in spec.segments:
        x1, y1 = points[segment.start]
        x2, y2 = points[segment.end]
        if math.hypot(x2 - x1, y2 - y1) < 1e-6:
            raise ValueError("A line has zero length.")
        dash = ' stroke-dasharray="9 8"' if segment.dashed else ""
        out.append(f'<line x1="{x1:g}" y1="{y1:g}" x2="{x2:g}" y2="{y2:g}"{dash}/>')
        # Arrowheads are real vector lines (no marker/filter/image compatibility traps).
        for enabled, x, y, dx, dy in [
            (segment.arrow_start, x1, y1, x1 - x2, y1 - y2),
            (segment.arrow_end, x2, y2, x2 - x1, y2 - y1),
        ]:
            if enabled:
                angle = math.atan2(dy, dx)
                ends = [
                    (x - 14 * math.cos(angle + a), y - 14 * math.sin(angle + a))
                    for a in [-0.4, 0.4]
                ]
                out.append(
                    f'<path d="M {ends[0][0]:g} {ends[0][1]:g} L {x:g} {y:g} L {ends[1][0]:g} {ends[1][1]:g}"/>'
                )
    out.append(
        '</g><g fill="#17332d" font-family="serif" font-style="italic" font-size="30" text-anchor="middle">'
    )
    for label in spec.labels:
        x, y = points[label.point]
        out.append(
            f'<text x="{x + label.dx:g}" y="{y + label.dy:g}">{escape(label.text)}</text>'
        )
    out.append("</g></svg>")
    return "".join(out)
