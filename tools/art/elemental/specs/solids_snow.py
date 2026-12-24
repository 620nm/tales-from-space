r"""
47-state `160x32` smooth-strip snow (`SNOW_SOLID_SPRITES`): a thin even cover and the
drift that stacks on it. A look draws both, so the drift keeps a wide inset and a shaded
south lip that read as a step over the cover's flat body.
"""
from __future__ import annotations

import math
from pathlib import Path
import sys
from typing import Any

if __package__:
    from .solids_helpers import build_layer, make_grid, periodic_wave, prune_lone_pixels, quadrant_sdf
else:
    _SPECS_DIR = str(Path(__file__).resolve().parent)
    if _SPECS_DIR not in sys.path:
        sys.path.insert(0, _SPECS_DIR)
    from solids_helpers import (  # type: ignore[import-not-found]
        build_layer, make_grid, periodic_wave, prune_lone_pixels, quadrant_sdf,
    )

SNOW_TINTS = [
    {"name": "HCN Frost", "label": "HCN Frost", "hex": "#B8DCF0"},
    {"name": "Water Snow", "label": "Water Snow", "hex": "#F4FAFF"},
]


TURN = 2.0 * math.pi / 32.0


def cover_token(x: int, y: int) -> str:
    swell = math.sin(TURN * x + 0.9 * math.sin(TURN * y)) * math.cos(TURN * y + 0.6)
    if swell >= 0.62:
        return "W"
    return "L" if swell <= -0.70 else "E"


def gen_solid_snow_smooth() -> list[dict[str, Any]]:
    fringe, halo, body = make_grid(160), make_grid(160), make_grid(160)
    for block in range(5):
        for y in range(32):
            for x in range(32):
                sdf = quadrant_sdf(block, x, y, margin=1.0, corner_radius=6.0)[0]
                depth = sdf + 1.3 * periodic_wave(x, y, seed=11)
                at = block * 32 + x
                if depth >= 3.2:
                    body[y][at] = cover_token(x, y)
                elif depth >= 1.6:
                    halo[y][at] = "E" if y < 16 else "L"
                elif depth >= 0.0:
                    fringe[y][at] = "L"
    prune_lone_pixels([fringe, halo, body])
    return [
        build_layer("frost_fringe", fringe, opacity=80),
        build_layer("thin_edge", halo, opacity=160),
        build_layer("snow_cover", body),
    ]


def drift_token(x: int, y: int) -> str:
    # Two wind-packed ripples a tile, each a lit crest over a soft hollow that
    # fades out along its length.
    ripple = 0 if (y + 2) % 32 < 16 else 1
    along = math.cos(TURN * (x - (9 if ripple == 0 else 24)))
    phase = (y + 2 + 2.4 * math.sin(TURN * x + 2.2 * ripple)) % 16.0 - 5.0
    if along > -0.4 and 0.0 <= phase < 1.6 + 2.0 * along:
        return "W"
    if along > 0.0 and 3.0 <= phase < 4.4 + 2.0 * along:
        return "L"
    return "E"


def gen_solid_snow_drift_smooth() -> list[dict[str, Any]]:
    shadow, lip, body = make_grid(160), make_grid(160), make_grid(160)
    for block in range(5):
        def depth_at(x: int, y: int) -> float:
            sdf = quadrant_sdf(block, x, y, margin=3.0, corner_radius=6.5)[0]
            return sdf + 1.2 * periodic_wave(x, y, seed=8)

        for y in range(32):
            for x in range(32):
                at = block * 32 + x
                depth = depth_at(x, y)
                if depth >= 0.0:
                    # The top face, its lit north rim and its shaded south lip.
                    if y >= 16 and block != 4 and any(
                        y + step < 32 and depth_at(x, y + step) < 0.0 for step in (1, 2)
                    ):
                        lip[y][at] = "C"
                    elif y < 16 and block != 4 and y > 0 and depth_at(x, y - 1) < 0.0:
                        body[y][at] = "W"
                    else:
                        body[y][at] = drift_token(x, y)
                elif depth >= -2.0 and y >= 16:
                    shadow[y][at] = "N"
                elif depth >= -1.0:
                    shadow[y][at] = "A"
    prune_lone_pixels([shadow, lip, body])
    return [
        build_layer("cast_shadow", shadow, opacity=112),
        build_layer("south_lip", lip),
        build_layer("drift_top", body),
    ]


def snow_strip(sprite_id: str, title: str, layers: list[dict[str, Any]], description: str, notes: str) -> dict[str, Any]:
    return {
        "id": sprite_id,
        "title": title,
        "element": "solid",
        "category": "solid_snow",
        "kind": "smooth_strip",
        "colorable": True,
        "require_top_light": False,
        "ase_relpath": f"assets/originals/art/matter/solids/{sprite_id}.aseprite",
        "tag": "idle",
        "default_tint": SNOW_TINTS[0]["hex"],
        "sample_tints": SNOW_TINTS,
        "description": description,
        "physics_notes": notes,
        "frames": [{"duration_ms": 200, "layers": layers}],
    }


SNOW_SOLID_SPRITES: dict[str, dict[str, Any]] = {
    "solid_snow_smooth": snow_strip(
        "solid_snow_smooth",
        "Thin Snow Cover (47-State Smooth)",
        gen_solid_snow_smooth(),
        "160x32 5-block strip: an even, quiet snow cover with a feathered edge (80/160/255).",
        "A dusting to a few millimeters of frost; the look's opacity and shade say how thick.",
    ),
    "solid_snow_drift_smooth": snow_strip(
        "solid_snow_drift_smooth",
        "Snow Drift (47-State Smooth)",
        gen_solid_snow_drift_smooth(),
        "160x32 5-block strip: a raised drift with wind ripples, a shaded south lip and a cast shadow.",
        "Drawn over `solid_snow_smooth`: the inset leaves the cover showing around a deeper tile.",
    ),
}
