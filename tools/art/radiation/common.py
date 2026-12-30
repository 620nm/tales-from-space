"""Shared pixel-art helpers and TfS palette utilities for P136 radiation assets."""
from __future__ import annotations

from pathlib import Path
import sys
from typing import Any

_SCRIPTS_DIR = "/home/josh/.agents/skills/tales-from-space-art/scripts"
if _SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, _SCRIPTS_DIR)

from aseprite_batch import P, blank_grid, mirror_x_rows, overlay_rows  # noqa: E402

EMPTY_32: list[str] = blank_grid(32, 32)

# All 47 reachable tgstation bitmask smoothing junctions (junction_bits.rs).
# Bits: N=1, S=2, E=4, W=8, NE=16, SE=32, SW=64, NW=128.
JUNCTIONS: tuple[int, ...] = (
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
    21, 23, 29, 31, 38, 39, 46, 47, 55, 63, 74, 75, 78, 79,
    95, 110, 111, 127, 137, 139, 141, 143, 157, 159, 175,
    191, 203, 207, 223, 239, 255,
)

BIT_N = 1 << 0
BIT_S = 1 << 1
BIT_E = 1 << 2
BIT_W = 1 << 3
BIT_NE = 1 << 4
BIT_SE = 1 << 5
BIT_SW = 1 << 6
BIT_NW = 1 << 7


def place(x0: int, y0: int, sub_rows: list[str], width: int = 32, height: int = 32) -> list[str]:
    """Paste a rectangular sub-grid at `(x0, y0)` onto a transparent canvas."""
    if not sub_rows:
        return blank_grid(width, height)
    h = len(sub_rows)
    w = len(sub_rows[0])
    for idx, row in enumerate(sub_rows):
        if len(row) != w:
            raise ValueError(f"Row {idx} width {len(row)} != expected {w}: {row!r}")
    if not (0 <= x0 and x0 + w <= width and 0 <= y0 and y0 + h <= height):
        raise ValueError(f"Sub-grid {w}x{h} at ({x0},{y0}) overflows {width}x{height}")
    canvas = [["."] * width for _ in range(height)]
    for dy, row in enumerate(sub_rows):
        for dx, ch in enumerate(row):
            if ch != ".":
                canvas[y0 + dy][x0 + dx] = ch
    return ["".join(r) for r in canvas]


def sym15(left_half_rows: list[str], y0: int = 0) -> list[str]:
    """Build a 32x32 grid symmetric about x=15.0 from rows spanning x=0..15 (width 16)."""
    canvas = [["."] * 32 for _ in range(32)]
    for dy, row in enumerate(left_half_rows):
        if len(row) != 16:
            raise ValueError(f"sym15 row {dy} width {len(row)} != 16: {row!r}")
        y = y0 + dy
        for x in range(16):
            ch = row[x]
            if ch != ".":
                canvas[y][x] = ch
                mx = 30 - x
                if 0 <= mx < 32:
                    canvas[y][mx] = ch
    return ["".join(r) for r in canvas]


def flip_x_32(rows: list[str]) -> list[str]:
    """Mirror a 32x32 grid horizontally across canvas center (x -> 31 - x)."""
    return [r[::-1] for r in rows]


def rot90_cw(rows: list[str]) -> list[str]:
    """Rotate a square grid 90 degrees clockwise."""
    n = len(rows)
    return ["".join(rows[n - 1 - y][x] for y in range(n)) for x in range(n)]


def make_layer(
    name: str,
    animated: bool,
    master_legend: dict[str, str],
    frames: list[list[str]],
    visible: bool = True,
    opacity: int = 255,
) -> dict[str, Any]:
    """Build a layer dict whose legend is pruned strictly to tokens present in `frames`."""
    used = sorted({ch for fr in frames for row in fr for ch in row if ch != "."})
    missing = [ch for ch in used if ch not in master_legend]
    if missing:
        raise KeyError(f"Layer {name!r} uses undefined legend keys: {missing}")
    return {
        "name": name,
        "animated": animated,
        "visible": visible,
        "opacity": opacity,
        "legend": {ch: master_legend[ch] for ch in used},
        "frames": frames,
    }


def static_layer(name: str, master_legend: dict[str, str], rows: list[str], frame_count: int) -> dict[str, Any]:
    """Build a static layer linked across all frames."""
    return make_layer(name, False, master_legend, [rows] * frame_count)


def build_smooth_wall_frame(
    j: int,
    *,
    outline: str,
    dark: str,
    mid: str,
    field: str,
    light: str,
    hi: str,
    rivet: str,
    accent: str | None = None,
) -> list[str]:
    """Generate one 32x32 planar-turf smooth wall tile for junction bitmask `j`."""
    has_n = bool(j & BIT_N)
    has_s = bool(j & BIT_S)
    has_e = bool(j & BIT_E)
    has_w = bool(j & BIT_W)
    has_ne = bool(j & BIT_NE)
    has_se = bool(j & BIT_SE)
    has_sw = bool(j & BIT_SW)
    has_nw = bool(j & BIT_NW)

    g = [[field] * 32 for _ in range(32)]

    # Subtle continuous bulkhead panel weld-seam lines crossing at tile center.
    for x in range(32):
        if g[15][x] == field:
            g[15][x] = mid
    for y in range(32):
        if g[y][15] == field:
            g[y][15] = mid
    # Center recessed inspection panel plate (subtle 12x12 inner chamfer, balanced top/bottom).
    for y in range(9, 23):
        for x in range(9, 23):
            if y in (9, 22) or x in (9, 22):
                g[y][x] = light if (y == 9 or x == 9) else mid
            elif 10 <= x <= 21 and 10 <= y <= 21:
                g[y][x] = mid if (x in (10, 21) or y in (10, 21)) else field

    # Optional subtle radiation-shielding / mineral center chevron mark (2px-thick, no lone px).
    if accent is not None:
        for x in range(13, 19):
            g[14][x] = accent
            g[15][x] = accent
            g[16][x] = dark
            g[17][x] = accent
            g[18][x] = accent

    # Exposed cardinal edges get 3px armored frame with gentle planar-turf bevels (|top-bottom| <= 12).
    if not has_n:
        for x in range(32):
            g[0][x] = outline
            g[1][x] = light
            g[2][x] = field
    if not has_s:
        for x in range(32):
            g[31][x] = outline
            g[30][x] = mid
            g[29][x] = field
    if not has_w:
        for y in range(32):
            g[y][0] = outline
            g[y][1] = light
            g[y][2] = field
    if not has_e:
        for y in range(32):
            g[y][31] = outline
            g[y][30] = dark
            g[y][29] = field

    # Outer corners (where two adjacent cardinals are exposed): crisp 2x2 corner plate.
    if not has_n and not has_w:
        for dy in range(4):
            for dx in range(4):
                g[dy][dx] = outline if (dy == 0 or dx == 0) else (hi if dy == 1 else light)
        g[2][2] = rivet
        g[2][3] = rivet
    if not has_n and not has_e:
        for dy in range(4):
            for dx in range(4):
                g[dy][31 - dx] = outline if (dy == 0 or dx == 0) else (light if dy == 1 else mid)
        g[2][29] = rivet
        g[2][28] = rivet
    if not has_s and not has_w:
        for dy in range(4):
            for dx in range(4):
                g[31 - dy][dx] = outline if (dy == 0 or dx == 0) else mid
        g[29][2] = rivet
        g[29][3] = rivet
    if not has_s and not has_e:
        for dy in range(4):
            for dx in range(4):
                g[31 - dy][31 - dx] = outline if (dy == 0 or dx == 0) else mid
        g[29][29] = rivet
        g[29][28] = rivet

    # Inner corner notches (both adjacent cardinals joined, diagonal NOT joined).
    def inner_corner(cx: int, cy: int, sx: int, sy: int) -> None:
        for dy in range(4):
            for dx in range(4):
                px, py = cx + sx * dx, cy + sy * dy
                if dx <= 1 and dy <= 1:
                    g[py][px] = outline
                elif dx <= 2 and dy <= 2:
                    g[py][px] = light if sy < 0 else mid
                else:
                    g[py][px] = mid

    if has_n and has_w and not has_nw:
        inner_corner(0, 0, 1, 1)
    if has_n and has_e and not has_ne:
        inner_corner(31, 0, -1, 1)
    if has_s and has_w and not has_sw:
        inner_corner(0, 31, 1, -1)
    if has_s and has_e and not has_se:
        inner_corner(31, 31, -1, -1)

    return ["".join(r) for r in g]


def build_smooth_window_frame(
    j: int,
    *,
    outline: str,
    frame_d: str,
    frame_m: str,
    frame_l: str,
    glass_d: str,
    glass_m: str,
    glass_l: str,
    shine: str,
) -> list[str]:
    """Generate one 32x32 translucent smooth uranium-glass window tile for junction `j`."""
    has_n = bool(j & BIT_N)
    has_s = bool(j & BIT_S)
    has_e = bool(j & BIT_E)
    has_w = bool(j & BIT_W)
    has_ne = bool(j & BIT_NE)
    has_se = bool(j & BIT_SE)
    has_sw = bool(j & BIT_SW)
    has_nw = bool(j & BIT_NW)

    g = [[glass_m] * 32 for _ in range(32)]

    # Symmetrical diagonal glass reflection bands (top-left & bottom-right balanced for planar-turf).
    for y in range(4, 28):
        for x in range(4, 28):
            d = x + y
            if d in (19, 20, 42, 43):
                g[y][x] = shine
            elif d in (21, 22, 40, 41):
                g[y][x] = glass_l
            elif d in (30, 31):
                g[y][x] = glass_d

    # Exposed cardinal edges get crisp 2px uranium-steel mullion (|top-bottom| <= 12).
    if not has_n:
        for x in range(32):
            g[0][x] = outline
            g[1][x] = frame_l
    if not has_s:
        for x in range(32):
            g[31][x] = outline
            g[30][x] = frame_l
    if not has_w:
        for y in range(32):
            g[y][0] = outline
            g[y][1] = frame_l
    if not has_e:
        for y in range(32):
            g[y][31] = outline
            g[y][30] = frame_m

    # Outer corners reinforce mullion.
    if not has_n and not has_w:
        for dy in range(2):
            for dx in range(2):
                g[dy][dx] = outline if (dy == 0 or dx == 0) else frame_l
    if not has_n and not has_e:
        for dy in range(2):
            for dx in range(2):
                g[dy][31 - dx] = outline if (dy == 0 or dx == 0) else frame_m
    if not has_s and not has_w:
        for dy in range(2):
            for dx in range(2):
                g[31 - dy][dx] = outline if (dy == 0 or dx == 0) else frame_m
    if not has_s and not has_e:
        for dy in range(2):
            for dx in range(2):
                g[31 - dy][31 - dx] = outline if (dy == 0 or dx == 0) else frame_m

    # Inner corner posts.
    def post(cx: int, cy: int, sx: int, sy: int) -> None:
        for dy in range(2):
            for dx in range(2):
                px, py = cx + sx * dx, cy + sy * dy
                g[py][px] = outline if (dx == 0 and dy == 0) else frame_l

    if has_n and has_w and not has_nw:
        post(0, 0, 1, 1)
    if has_n and has_e and not has_ne:
        post(31, 0, -1, 1)
    if has_s and has_w and not has_sw:
        post(0, 31, 1, -1)
    if has_s and has_e and not has_se:
        post(31, 31, -1, -1)

    return ["".join(r) for r in g]


def make_smooth_tags() -> list[dict[str, Any]]:
    """Build 1-frame tags named by each of the 47 reachable junction numbers."""
    return [{"name": str(j), "from": i + 1, "to": i + 1} for i, j in enumerate(JUNCTIONS)]


__all__ = [
    "BIT_E", "BIT_N", "BIT_NE", "BIT_NW", "BIT_S", "BIT_SE", "BIT_SW", "BIT_W",
    "EMPTY_32", "JUNCTIONS", "P", "blank_grid", "build_smooth_wall_frame",
    "build_smooth_window_frame", "flip_x_32", "make_layer", "make_smooth_tags",
    "mirror_x_rows", "overlay_rows", "place", "rot90_cw", "static_layer", "sym15",
]
