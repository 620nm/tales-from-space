r"""
Neutral-grayscale pixel-art generators and specs for Tales from Space Terrestrial
natural full-height walls (`WALL_SPRITES`):
  - `terrain_rock_wall_smooth` (+ `flat_1..3`): generic fractured natural rock wall
    (tints to basalt, silica, iron-oxide/Mars rust, granite, or generic stone).
  - `terrain_ice_wall_smooth` (+ `flat_1..3`): crystalline faceted glacial ice wall
    override (broad glassy cleavage facets, sharp specular flutes, translucent-feel depth).
  - `terrain_sandstone_wall_smooth` (+ `flat_1..3`): stratified sedimentary sandstone
    wall (continuous horizontal bedding bands, wind-planed flat-bedded caprock).

Every wall strip is a 100% opaque 160x32 5-block smooth strip (binary alpha 255)
because full terrain blocks (`Block::Full`) carry no substrate beneath them.
"""
from __future__ import annotations

from collections import Counter
from collections.abc import Callable
import math
from pathlib import Path
import sys
from typing import Any

if __package__:
    from .helpers import (
        edge_distance_32,
        flat_variant_ring_mismatch,
        make_grid,
        periodic_delta,
        split_by_token_sets,
        sym_cos,
        torus_wave,
    )
else:
    _TERRESTRIAL_DIR = str(Path(__file__).resolve().parents[1])
    if _TERRESTRIAL_DIR not in sys.path:
        sys.path.insert(0, _TERRESTRIAL_DIR)
    from specs.helpers import (  # type: ignore[import-not-found]
        edge_distance_32,
        flat_variant_ring_mismatch,
        make_grid,
        periodic_delta,
        split_by_token_sets,
        sym_cos,
        torus_wave,
    )


# ==============================================================================
# Seam-Safe Interior Envelope & Shared Anisotropic Voronoi Cap Helpers
# ==============================================================================
def _quad_interior_weight(t: int) -> float:
    r"""
    Smooth weight in [0, 1] that vanishes at quadrant & tile seam coordinates
    `{0, 15, 16, 31}` so organic asymmetric detail breaks symmetry inside each
    16px quadrant half without introducing any seam discontinuity.
    """
    local = t if t < 16 else (31 - t)
    d_seam = min(local, 15 - local)
    return min(1.0, d_seam / 3.0)


def _voronoi_cells_32(
    seeds: list[tuple[float, float, float, float]],
    aniso_x: float,
    aniso_y: float,
    warp_amp: float,
    warp_seed: float,
    inner_seeds: list[tuple[float, float, float, float]] | None = None,
    inner_reach: float = 4.2,
    edge_keep: int = 4,
) -> tuple[list[list[int]], list[list[float]], list[list[float]]]:
    r"""
    Build 32x32 periodic Voronoi cell ids plus per-pixel signed offset `(dx, dy)`
    from the winning cell center (for 3D relief/facet directional lighting).
    """
    all_seeds = [(s, False) for s in seeds] + [(s, True) for s in (inner_seeds or [])]

    def eval_pass(use_inner: bool) -> tuple[list[list[int]], list[list[float]], list[list[float]]]:
        cid = [[0] * 32 for _ in range(32)]
        cdx = [[0.0] * 32 for _ in range(32)]
        cdy = [[0.0] * 32 for _ in range(32)]
        active = all_seeds if use_inner else [(s, False) for s in seeds]
        for y in range(32):
            for x in range(32):
                w1 = torus_wave(x, y, warp_seed)
                w2 = torus_wave(x * 2, y * 2, warp_seed + 1.9)
                wx = (x + 0.5 + warp_amp * (0.72 * w1 + 0.28 * w2)) % 32.0
                wy = (
                    y
                    + 0.5
                    + warp_amp
                    * (
                        0.72 * torus_wave(x, y, warp_seed + 3.1)
                        + 0.28 * torus_wave(x * 2, y * 2, warp_seed + 5.2)
                    )
                ) % 32.0
                edge = edge_distance_32(x, y)
                best_d = 1e9
                best_i = 0
                best_dx = 0.0
                best_dy = 0.0
                for idx, ((sx, sy, sc, ang), inner) in enumerate(active):
                    dx = periodic_delta(wx, sx, 32.0)
                    dy = periodic_delta(wy, sy, 32.0)
                    ca, sa = math.cos(ang), math.sin(ang)
                    ux = (dx * ca + dy * sa) * aniso_x
                    uy = (-dx * sa + dy * ca) * aniso_y
                    d = math.hypot(ux, uy) / sc
                    if inner:
                        d += inner_reach / (1.0 + edge)
                    if d < best_d:
                        best_d = d
                        best_i = idx
                        best_dx = dx / max(sc, 0.3)
                        best_dy = dy / max(sc, 0.3)
                cid[y][x] = best_i
                cdx[y][x] = best_dx
                cdy[y][x] = best_dy
        return cid, cdx, cdy

    cid, cdx, cdy = eval_pass(False)
    if inner_seeds:
        plain_cid, plain_dx, plain_dy = cid, cdx, cdy
        cid, cdx, cdy = eval_pass(True)
        for y in range(32):
            for x in range(32):
                if edge_distance_32(x, y) < edge_keep:
                    cid[y][x] = plain_cid[y][x]
                    cdx[y][x] = plain_dx[y][x]
                    cdy[y][x] = plain_dy[y][x]

    for _ in range(2):
        nxt = [row[:] for row in cid]
        for y in range(32):
            for x in range(32):
                c0 = cid[y][x]
                nbs = [
                    cid[(y - 1) % 32][x],
                    cid[(y + 1) % 32][x],
                    cid[y][(x - 1) % 32],
                    cid[y][(x + 1) % 32],
                ]
                if sum(1 for nb in nbs if nb == c0) <= 1:
                    nxt[y][x] = Counter(nbs).most_common(1)[0][0]
        cid = nxt

    return cid, cdx, cdy


def _four_connected_crevices(
    cid: list[list[int]],
    warp_seed: float,
    taper_thresh: float,
) -> tuple[list[list[bool]], list[list[bool]], list[list[bool]]]:
    """Compute 4-connected orthogonal crevice mask with 2x2 diagonal elbow completion."""
    crevice = [[False] * 32 for _ in range(32)]
    soft_seam = [[False] * 32 for _ in range(32)]
    horiz_drop = [[False] * 32 for _ in range(32)]

    for y in range(32):
        yn = (y - 1) % 32
        for x in range(32):
            xw = (x - 1) % 32
            dn = cid[y][x] != cid[yn][x]
            dw = cid[y][x] != cid[y][xw]
            if dn or dw:
                gate = torus_wave(x, y, warp_seed + 4.7)
                if gate >= taper_thresh:
                    crevice[y][x] = True
                    if dn:
                        horiz_drop[y][x] = True
                else:
                    soft_seam[y][x] = True

    for y in range(32):
        for x in range(32):
            if not crevice[y][x]:
                continue
            has_nb = any(
                crevice[(y + dy) % 32][(x + dx) % 32]
                for dy in (-1, 0, 1)
                for dx in (-1, 0, 1)
                if (dx, dy) != (0, 0)
            )
            if not has_nb:
                crevice[y][x] = False
                horiz_drop[y][x] = False
                soft_seam[y][x] = True

    bridged = True
    while bridged:
        bridged = False
        for y in range(32):
            y1 = (y + 1) % 32
            for x in range(32):
                x1 = (x + 1) % 32
                a, b, c, d = crevice[y][x], crevice[y][x1], crevice[y1][x], crevice[y1][x1]
                if a and d and (not b) and (not c):
                    crevice[y1][x] = True
                    bridged = True
                elif b and c and (not a) and (not d):
                    crevice[y1][x1] = True
                    bridged = True

    return crevice, soft_seam, horiz_drop


# ==============================================================================
# Shared 5-Block Full-Tile Opaque 3/4 Oblique Wall Assembler
# ==============================================================================
def _assemble_wall_strip(
    roof_32: list[list[str]],
    *,
    north_wiggle: Callable[[int], float],
    south_wiggle: Callable[[int], float],
    side_wiggle: Callable[[int], float],
    north_height: float,
    south_height: float,
    side_width: float,
    shade_north: Callable[[int, float, float], str],
    shade_south: Callable[[int, float, float], str],
    shade_side: Callable[[int, float, bool, float], str],
    shade_nw_ne_corner: Callable[[int, int, float, float, bool, float, float], str],
    shade_sw_se_corner: Callable[[int, int, float, float, bool, float, float], str],
) -> list[list[str]]:
    r"""
    Assemble a 160x32 5-block full-tile opaque natural wall strip with exact seam
    continuity across intra-tile quadrant joins (`x=15|16`, `y=15|16`) and inter-tile
    joins (`B2<->B2`, `B3<->B2`, `B1<->B1`, `B3<->B1`, `B4<->B4`).

    Every coordinate `(x, y)` is populated (100% opaque, binary alpha 255).
    """
    master = make_grid(160, 32, "N")

    for block in range(5):
        ox = block * 32
        for y in range(32):
            is_north = y < 16
            u_v = (y + 0.5) if is_north else (31.5 - y)
            w_side = side_wiggle(y)
            h_side = side_width + w_side

            for x in range(32):
                is_west = x < 16
                u_h = (x + 0.5) if is_west else (31.5 - x)
                w_n = north_wiggle(x)
                w_s = south_wiggle(x)
                h_n = north_height + w_n
                h_s = south_height + w_s

                if block == 4:
                    tok = roof_32[y][x]
                elif block == 1:
                    if u_h < h_side:
                        tok = shade_side(y, u_h, is_west, h_side)
                    else:
                        tok = roof_32[y][x]
                elif block == 2:
                    if is_north:
                        if u_v < h_n:
                            tok = shade_north(x, u_v, h_n)
                        else:
                            tok = roof_32[y][x]
                    else:
                        if u_v < h_s:
                            tok = shade_south(x, u_v, h_s)
                        else:
                            tok = roof_32[y][x]
                elif block == 0:
                    if is_north:
                        if u_h < h_side and u_v < h_n:
                            tok = shade_nw_ne_corner(x, y, u_h, u_v, is_west, h_side, h_n)
                        elif u_h < h_side:
                            tok = shade_side(y, u_h, is_west, h_side)
                        elif u_v < h_n:
                            tok = shade_north(x, u_v, h_n)
                        else:
                            tok = roof_32[y][x]
                    else:
                        if u_v >= h_s:
                            if u_h < h_side:
                                tok = shade_side(y, u_h, is_west, h_side)
                            else:
                                tok = roof_32[y][x]
                        elif u_h < h_side:
                            tok = shade_sw_se_corner(x, y, u_h, u_v, is_west, h_side, h_s)
                        else:
                            tok = shade_south(x, u_v, h_s)
                else:  # block == 3 (concave inner corner elbows)
                    dh = max(0.0, u_h - 0.5)
                    dv = max(0.0, u_v - 0.5)
                    s_side = max(1e-6, h_side - 0.5)
                    a = dh / s_side
                    if is_north:
                        s_n = max(1e-6, h_n - 0.5)
                        b = dv / s_n
                        rho = math.hypot(a, b)
                        if rho >= 1.0:
                            tok = roof_32[y][x]
                        else:
                            t = b / max(1e-6, a + b)
                            if t >= 0.50:
                                uv_eq = 0.5 + rho * s_n
                                tok = shade_north(x, uv_eq, h_n)
                            else:
                                uh_eq = 0.5 + rho * s_side
                                tok = shade_side(y, uh_eq, is_west, h_side)
                    else:
                        s_s = max(1e-6, h_s - 0.5)
                        b = dv / s_s
                        rho = math.hypot(a, b)
                        if rho >= 1.0:
                            tok = roof_32[y][x]
                        else:
                            t = b / max(1e-6, a + b)
                            if t >= 0.35:
                                uv_eq = 0.5 + rho * s_s
                                tok = shade_south(x, uv_eq, h_s)
                            else:
                                uh_eq = 0.5 + rho * s_side
                                tok = shade_side(y, uh_eq, is_west, h_side)

                master[y][ox + x] = tok

    return master


# ==============================================================================
# 1. `terrain_rock_wall_smooth` — Generic Fractured Natural Rock Wall
#    Asymmetric multi-scale craggy boulders, organic broken rock rims (never
#    ruler-straight), sunlit undulating brow crest, and 13px sheer cliff face.
# ==============================================================================
_ROCK_WALL_SEEDS: list[tuple[float, float, float, float]] = [
    (5.4, 4.8, 1.60, 0.36),
    (20.6, 3.6, 1.02, -0.44),
    (28.8, 10.4, 0.82, 0.52),
    (12.2, 15.8, 1.66, -0.26),
    (25.2, 18.6, 1.16, 0.42),
    (4.0, 24.4, 1.18, 0.34),
    (19.4, 26.8, 1.44, -0.32),
]

_ROCK_WALL_FLAT_SEEDS: list[list[tuple[float, float, float, float]]] = [
    [(11.4, 10.6, 1.32, 0.38), (21.6, 20.8, 1.24, -0.42), (14.8, 22.4, 0.96, 0.18)],
    [(20.2, 9.8, 1.36, -0.26), (10.4, 19.6, 1.28, 0.48), (22.8, 17.8, 1.02, -0.14)],
    [(15.8, 15.2, 1.48, 0.58), (8.8, 11.4, 1.04, -0.38), (22.4, 11.8, 1.05, 0.24)],
]

_ROCK_WALL_LAYERS: list[tuple[str, set[str], int]] = [
    ("wall_outline_and_clefts", {"K", "O", "B", "S"}, 255),
    ("wall_stone_body", {"M", "N", "A"}, 255),
    ("wall_brow_and_ridges", {"C", "L", "E"}, 255),
]


def _rock_wall_cap_32(
    inner_seeds: list[tuple[float, float, float, float]] | None = None,
) -> list[list[str]]:
    """Build rugged multi-scale fractured cave rock cap with crisp basalt-readable relief."""
    cid, cdx, cdy = _voronoi_cells_32(
        _ROCK_WALL_SEEDS,
        aniso_x=0.84,
        aniso_y=1.18,
        warp_amp=2.15,
        warp_seed=2.3,
        inner_seeds=inner_seeds,
        inner_reach=4.2,
        edge_keep=4,
    )
    crevice, soft_seam, horiz_drop = _four_connected_crevices(cid, warp_seed=2.3, taper_thresh=-0.20)
    tile = make_grid(32, 32, "N")

    for y in range(32):
        yn = (y - 1) % 32
        yn2 = (y - 2) % 32
        ys = (y + 1) % 32
        for x in range(32):
            xw = (x - 1) % 32
            w_mod = torus_wave(x, y, 4.6)
            relief = -0.25 * cdx[y][x] - 0.62 * cdy[y][x] + 0.65 * w_mod

            if crevice[y][x]:
                tile[y][x] = "B" if (horiz_drop[y][x] and w_mod > 0.24) else "S"
                continue

            if soft_seam[y][x]:
                tile[y][x] = "M"
                continue

            # Selective sunlit overhang ridge lip along horizontal rock drops (reads well even on dark basalt!)
            if horiz_drop[ys][x] and w_mod > 0.02:
                tile[y][x] = "L" if w_mod > 0.42 else "C"
                continue

            if crevice[yn][x] or crevice[y][xw]:
                tile[y][x] = "S" if (horiz_drop[yn][x] and w_mod > 0.34) else "M"
                continue

            if horiz_drop[yn2][x] and w_mod > 0.16:
                tile[y][x] = "M"
                continue

            # Sculpted boulder mass: sunlit upper crowns A, rugged body N, deep shadow pockets M
            if relief > 1.35:
                tile[y][x] = "A"
            elif relief < -1.25 or (cid[y][x] % 3 == 2 and w_mod < -0.22):
                tile[y][x] = "M"
            else:
                tile[y][x] = "N"

    return tile


def gen_terrain_rock_wall_smooth() -> list[dict[str, Any]]:
    roof_32 = _rock_wall_cap_32()

    def w_north(x: int) -> float:
        return 0.65 * sym_cos(x, 1) - 0.52 * sym_cos(x, 2) + 0.35 * sym_cos(x, 3)

    def w_south(x: int) -> float:
        # Organic craggy overhanging rock brow undulation (±1.2 px, no central pinch)
        return -0.58 * sym_cos(x, 2) + 0.62 * sym_cos(x, 1) + 0.42 * sym_cos(x, 3)

    def w_side(y: int) -> float:
        # Craggy stepped side flank width so N-S wall edges read rocky, never ruler-straight
        return 0.68 * sym_cos(y, 1) - 0.48 * sym_cos(y, 2) + 0.34 * sym_cos(y, 3)

    def shade_north(x: int, u_v: float, h_n: float) -> str:
        w_in = _quad_interior_weight(x)
        # Organic rocky indentation of the dark perimeter edge (1..2 px depth)
        rim_dip = 0.48 * (-sym_cos(x, 2) + 0.55 * sym_cos(x, 3) + 0.65 * w_in * torus_wave(x, 2, 1.3))
        out_depth = 1.15 + max(0.0, rim_dip)
        if u_v < out_depth:
            return "O" if u_v < 1.15 else "B"
        frac = (u_v - out_depth) / max(1e-6, h_n - out_depth)
        is_cleft = rim_dip > 0.42
        if frac < 0.42:
            return "N" if is_cleft else ("E" if sym_cos(x, 1) > 0.15 else "L")
        if frac < 0.75:
            return "M" if is_cleft else "C"
        return "M" if is_cleft else "A"

    def shade_south(x: int, u_v: float, h_s: float) -> str:
        frac = (u_v - 0.5) / max(1e-6, h_s - 0.5)
        y_px = int(round(31.5 - u_v)) % 32
        w_in = _quad_interior_weight(x)
        # Jagged, slightly angled vertical fault lines (never ruler-straight vertical stripes)
        zig = 0.65 * w_in * torus_wave(x * 1.45 + 0.55 * y_px, y_px * 0.75, 3.8)
        col_field = -0.78 * sym_cos(x, 2) + 0.44 * sym_cos(x, 3) + zig
        is_fissure = col_field > 0.94
        is_buttress = col_field < -0.38
        ledge_wave = 0.068 * sym_cos(x, 1) + 0.055 * w_in * torus_wave(x, 24, 6.1)

        # Grounding base contact line with rocky talus footholds (breaks straight bottom ruler)
        if u_v < 1.20:
            return "O" if is_buttress else "K"
        if u_v < 2.25:
            if is_fissure:
                return "K"
            return "S" if (is_buttress and sym_cos(x, 3) < -0.15) else "B"

        # Lower deep-shadowed sheer cliff (y = 26..29)
        if frac < 0.39 + ledge_wave:
            if is_fissure:
                return "O" if frac < 0.26 else "B"
            if is_buttress:
                return "N" if frac > 0.30 else ("M" if frac > 0.20 else "S")
            return "S" if frac > 0.22 else "B"

        # Mid-wall fractured rock crag / shelf catching grazing light
        if frac < 0.48 + ledge_wave:
            if is_fissure:
                return "B"
            return "C" if (is_buttress and sym_cos(x, 1) > -0.10) else ("A" if is_buttress else "N")

        # Tuck shadow directly beneath mid-wall rock overhang
        if frac < 0.56 + ledge_wave:
            return "B" if is_fissure else "S"

        # Upper sheer craggy rock pillars (y = 21..24)
        if frac < 0.79:
            if is_fissure:
                return "B" if frac < 0.70 else "S"
            if is_buttress:
                return "C" if frac > 0.69 else "A"
            return "N" if frac > 0.66 else "M"

        # Sharp overhang shadow undercut directly below brow ridge
        if frac < 0.87:
            return "B" if is_fissure else "S"

        # Sunlit overhanging craggy brow ridge
        if is_fissure:
            return "N"
        return "E" if (is_buttress or sym_cos(x, 1) > 0.30) else "L"

    def shade_side(y: int, u_h: float, is_west: bool, h_side: float) -> str:
        w_in = _quad_interior_weight(y)
        rim_dip = 0.50 * (-sym_cos(y, 2) + 0.52 * sym_cos(y, 3) + 0.60 * w_in * torus_wave(3, y, 2.7))
        out_depth = 1.15 + max(0.0, rim_dip)
        if u_h < out_depth:
            if is_west:
                return "O" if u_h < 1.15 else "B"
            return "K" if u_h < 1.15 else "O"
        frac = (u_h - out_depth) / max(1e-6, h_side - out_depth)
        is_cleft = rim_dip > 0.42
        if is_west:
            if frac < 0.44:
                return "N" if is_cleft else "L"
            if frac < 0.76:
                return "M" if is_cleft else "C"
            return "M" if is_cleft else "A"
        if frac < 0.44:
            return "O" if is_cleft else "B"
        if frac < 0.76:
            return "B" if is_cleft else "S"
        return "S" if is_cleft else "M"

    def shade_nw_ne_corner(
        x: int, y: int, u_h: float, u_v: float, is_west: bool, h_side: float, h_n: float,
    ) -> str:
        if u_h < 1.25 or u_v < 1.25 or (u_h < 2.10 and u_v < 2.10):
            return "O" if is_west else "K"
        d = min((u_h - 1.25) / max(1e-6, h_side - 1.25), (u_v - 1.25) / max(1e-6, h_n - 1.25))
        if is_west:
            if d < 0.42:
                return "E"
            if d < 0.74:
                return "L"
            return "C"
        if d < 0.38:
            return "S" if u_h < u_v else "L"
        if d < 0.72:
            return "M" if u_h < u_v else "C"
        return "N" if u_h < u_v else "A"

    def shade_sw_se_corner(
        x: int, y: int, u_h: float, u_v: float, is_west: bool, h_side: float, h_s: float,
    ) -> str:
        if u_h < 1.25:
            return "O" if is_west else "K"
        if u_v < 1.20:
            return "K"
        if u_v < 2.25:
            return "O" if not is_west else "B"
        frac_v = (u_v - 0.5) / max(1e-6, h_s - 0.5)
        frac_h = (u_h - 0.5) / max(1e-6, h_side - 0.5)
        if frac_v >= 0.87:
            return "E" if is_west else ("A" if frac_h < 0.52 else "C")
        if is_west:
            if frac_h < 0.44:
                return "N" if frac_v > 0.50 else "M"
            return shade_south(x, u_v, h_s)
        if frac_h < 0.46:
            return "B" if frac_v < 0.55 else "S"
        if frac_h < 0.76:
            return "S" if frac_v < 0.62 else "M"
        return shade_south(x, u_v, h_s)

    master = _assemble_wall_strip(
        roof_32,
        north_wiggle=w_north,
        south_wiggle=w_south,
        side_wiggle=w_side,
        north_height=4.5,
        south_height=13.0,
        side_width=4.5,
        shade_north=shade_north,
        shade_south=shade_south,
        shade_side=shade_side,
        shade_nw_ne_corner=shade_nw_ne_corner,
        shade_sw_se_corner=shade_sw_se_corner,
    )
    layers = split_by_token_sets(master, _ROCK_WALL_LAYERS)
    return [{"duration_ms": 200, "layers": layers}]


# ==============================================================================
# 2. `terrain_ice_wall_smooth` — Crystalline Faceted Glacial Ice Wall Override
#    Clean broad translucent crystal cleavage planes (calm glossy facets, zero
#    gritty speckle), crisp #FFFFFF specular ridges, and diagonal refraction beams.
# ==============================================================================
_ICE_WALL_SEEDS: list[tuple[float, float, float, float]] = [
    # 6 broad angular glacier crystal facets (shifted clear of x/y={0,15,16,31} seams)
    (2.8, 6.6, 1.72, 0.54),
    (17.4, 5.8, 1.32, -0.62),
    (27.8, 13.8, 1.12, 0.44),
    (9.4, 17.8, 1.82, -0.46),
    (22.6, 22.4, 1.46, 0.58),
    (5.2, 28.4, 1.44, -0.52),
]

_ICE_WALL_FLAT_SEEDS: list[list[tuple[float, float, float, float]]] = [
    [(12.2, 11.2, 1.52, 0.60), (20.8, 20.4, 1.44, -0.50), (14.2, 22.4, 1.16, 0.34)],
    [(20.6, 10.4, 1.50, -0.58), (10.4, 20.2, 1.46, 0.46), (22.4, 18.2, 1.22, 0.20)],
    [(16.2, 15.6, 1.62, -0.42), (9.4, 11.0, 1.26, 0.66), (22.0, 12.2, 1.18, -0.35)],
]

_ICE_WALL_LAYERS: list[tuple[str, set[str], int]] = [
    ("glacial_depth_and_base", {"B", "S", "M"}, 255),
    ("crystal_facets", {"N", "A", "C", "L"}, 255),
    ("specular_crystal_edges", {"E", "W"}, 255),
]


def _ice_wall_cap_32(
    inner_seeds: list[tuple[float, float, float, float]] | None = None,
) -> list[list[str]]:
    """Build clean broad glassy glacier crystal facets with sharp specular ridges."""
    cid, _cdx, _cdy = _voronoi_cells_32(
        _ICE_WALL_SEEDS,
        aniso_x=0.72,
        aniso_y=1.32,
        warp_amp=0.42,  # Straight angular crystalline cleavage facets
        warp_seed=5.7,
        inner_seeds=inner_seeds,
        inner_reach=3.6,
        edge_keep=4,
    )
    crevice, soft_seam, horiz_drop = _four_connected_crevices(cid, warp_seed=5.7, taper_thresh=-0.18)
    tile = make_grid(32, 32, "C")

    # Calm glossy facet reflectance per crystal shard (inner seeds contrast cleanly with plain facets)
    facet_tone = ("L", "C", "L", "A", "C", "L", "A", "E", "C", "L", "A", "C")

    for y in range(32):
        yn = (y - 1) % 32
        ys = (y + 1) % 32
        for x in range(32):
            xw = (x - 1) % 32
            w_mod = torus_wave(x, y, 7.4)
            # Clean diagonal glassy reflection slash (period 16 divides 32 cleanly!)
            diag = (x + y) % 16
            sheen_hi = diag == 3 and w_mod > 0.35
            sheen = diag == 4 and w_mod > 0.10

            if crevice[y][x]:
                # Crisp translucent internal cleavage line (cool N/A, never gritty dark dots)
                tile[y][x] = "N" if (horiz_drop[y][x] or w_mod > 0.05) else "A"
                continue

            if soft_seam[y][x]:
                tile[y][x] = "A"
                continue

            # Sparkling white specular catch-edge ONLY on sun-facing horizontal crystal ridges
            if horiz_drop[ys][x] and w_mod > -0.12:
                tile[y][x] = "W" if w_mod > 0.18 else "E"
                continue

            # Soft cool refraction band 1px SE of a horizontal crystal step
            if horiz_drop[yn][x]:
                tile[y][x] = "A" if w_mod > -0.15 else "C"
                continue

            base = facet_tone[cid[y][x] % len(facet_tone)]
            if sheen_hi:
                tile[y][x] = "W" if base == "L" else "E"
            elif sheen:
                tile[y][x] = "E" if base in ("C", "L") else "L"
            else:
                tile[y][x] = base

    return tile


def gen_terrain_ice_wall_smooth() -> list[dict[str, Any]]:
    roof_32 = _ice_wall_cap_32()

    def w_north(x: int) -> float:
        return 0.45 * sym_cos(x, 1) - 0.35 * sym_cos(x, 2) + 0.25 * sym_cos(x, 4)

    def w_south(x: int) -> float:
        # Sharp faceted angular crystal peaks along brow
        return -0.52 * sym_cos(x, 2) + 0.56 * sym_cos(x, 1) + 0.34 * sym_cos(x, 3)

    def w_side(y: int) -> float:
        return 0.45 * sym_cos(y, 1) - 0.35 * sym_cos(y, 2) + 0.22 * sym_cos(y, 4)

    def shade_north(x: int, u_v: float, h_n: float) -> str:
        w_in = _quad_interior_weight(x)
        rim_dip = 0.42 * (-sym_cos(x, 2) + 0.48 * sym_cos(x, 3) + 0.55 * w_in * torus_wave(x, 1, 5.1))
        out_depth = 1.15 + max(0.0, rim_dip)
        if u_v < out_depth:
            return "S" if u_v < 1.15 else "M"
        frac = (u_v - out_depth) / max(1e-6, h_n - out_depth)
        is_groove = rim_dip > 0.38
        if frac < 0.44:
            return "L" if is_groove else "W"
        if frac < 0.76:
            return "C" if is_groove else "E"
        return "A" if is_groove else "L"

    def shade_south(x: int, u_v: float, h_s: float) -> str:
        frac = (u_v - 0.5) / max(1e-6, h_s - 0.5)
        y_px = int(round(31.5 - u_v)) % 32
        w_in = _quad_interior_weight(x)
        asym = 0.56 * w_in * torus_wave(x * 1.25, y_px * 0.40, 7.7)
        flute_f = -0.76 * sym_cos(x, 2) + 0.44 * sym_cos(x, 3) + asym
        is_groove = flute_f > 0.88
        is_prism = flute_f < -0.40
        # Diagonal translucent light shaft cutting cleanly across vertical crystal planes
        diag_pos = (x + y_px) % 16
        diag_hi = diag_pos == 5 and not is_groove
        diag_mid = diag_pos == 6 and not is_groove

        # Deep glacial grounding base (separates ice wall sharply from pale ice sheets!)
        if u_v < 1.20:
            return "S" if is_prism else "B"
        if u_v < 2.20:
            return "M" if is_prism else "S"

        # Deep lower translucent glacier core (y = 26..29)
        if frac < 0.41:
            if is_groove:
                return "S" if frac < 0.26 else "M"
            if diag_hi:
                return "C" if is_prism else "A"
            if is_prism:
                return "A" if frac > 0.25 else "N"
            return "N" if (diag_mid or frac > 0.28) else "M"

        # Mid translucent faceted crystal refraction band (y = 24..25)
        if frac < 0.53:
            if is_groove:
                return "M"
            if diag_hi or is_prism:
                return "E" if diag_hi else "L"
            return "C" if diag_mid else "A"

        # Upper fluted crystal pillars (y = 21..24)
        if frac < 0.80:
            if is_groove:
                return "M" if frac < 0.66 else "N"
            if diag_hi:
                return "W" if frac > 0.62 else "E"
            if is_prism:
                return "E" if frac > 0.64 else "L"
            return "L" if (diag_mid or frac > 0.68) else "C"

        # Crisp translucent icy refraction step just below sparkling frost brow
        if frac < 0.87:
            return "M" if is_groove else "N"

        # Sparkling white specular crystal brow crest
        if is_groove:
            return "L"
        return "W" if (is_prism or diag_hi or sym_cos(x, 1) > 0.0) else "E"

    def shade_side(y: int, u_h: float, is_west: bool, h_side: float) -> str:
        w_in = _quad_interior_weight(y)
        rim_dip = 0.44 * (-sym_cos(y, 2) + 0.45 * sym_cos(y, 3) + 0.50 * w_in * torus_wave(2, y, 6.2))
        out_depth = 1.15 + max(0.0, rim_dip)
        if u_h < out_depth:
            if is_west:
                return "S" if u_h < 1.15 else "M"
            return "B" if u_h < 1.15 else "S"
        frac = (u_h - out_depth) / max(1e-6, h_side - out_depth)
        is_groove = rim_dip > 0.38
        if is_west:
            if frac < 0.44:
                return "L" if is_groove else "W"
            if frac < 0.76:
                return "C" if is_groove else "E"
            return "A" if is_groove else "L"
        if frac < 0.44:
            return "S" if is_groove else "M"
        if frac < 0.76:
            return "M" if is_groove else "N"
        return "N" if is_groove else "A"

    def shade_nw_ne_corner(
        x: int, y: int, u_h: float, u_v: float, is_west: bool, h_side: float, h_n: float,
    ) -> str:
        if u_h < 1.25 or u_v < 1.25 or (u_h < 2.10 and u_v < 2.10):
            return "S" if is_west else "B"
        d = min((u_h - 1.25) / max(1e-6, h_side - 1.25), (u_v - 1.25) / max(1e-6, h_n - 1.25))
        if is_west:
            if d < 0.45:
                return "W"
            if d < 0.76:
                return "E"
            return "L"
        if d < 0.40:
            return "M" if u_h < u_v else "E"
        if d < 0.74:
            return "N" if u_h < u_v else "L"
        return "A" if u_h < u_v else "C"

    def shade_sw_se_corner(
        x: int, y: int, u_h: float, u_v: float, is_west: bool, h_side: float, h_s: float,
    ) -> str:
        if u_h < 1.25:
            return "S" if is_west else "B"
        if u_v < 1.20:
            return "B"
        if u_v < 2.20:
            return "S"
        frac_v = (u_v - 0.5) / max(1e-6, h_s - 0.5)
        frac_h = (u_h - 0.5) / max(1e-6, h_side - 0.5)
        if frac_v >= 0.87:
            return "W" if is_west else ("L" if frac_h < 0.52 else "E")
        if is_west:
            if frac_h < 0.44:
                return "L" if frac_v > 0.52 else "A"
            return shade_south(x, u_v, h_s)
        if frac_h < 0.46:
            return "S" if frac_v < 0.55 else "M"
        if frac_h < 0.76:
            return "M" if frac_v < 0.62 else "N"
        return shade_south(x, u_v, h_s)

    master = _assemble_wall_strip(
        roof_32,
        north_wiggle=w_north,
        south_wiggle=w_south,
        side_wiggle=w_side,
        north_height=4.4,
        south_height=13.0,
        side_width=4.4,
        shade_north=shade_north,
        shade_south=shade_south,
        shade_side=shade_side,
        shade_nw_ne_corner=shade_nw_ne_corner,
        shade_sw_se_corner=shade_sw_se_corner,
    )
    layers = split_by_token_sets(master, _ICE_WALL_LAYERS)
    return [{"duration_ms": 200, "layers": layers}]


# ==============================================================================
# 3. `terrain_sandstone_wall_smooth` — Stratified Sedimentary Sandstone Wall
#    Staggered wind-planed sandstone caprock benches (ZERO k=2 horizontal banding
#    across 4x4 expanses!) + continuous horizontally-banded canyon wall strata.
# ==============================================================================
_SANDSTONE_WALL_SEEDS: list[tuple[float, float, float, float]] = [
    # Staggered elongated horizontal sedimentary caprock benches (zero periodic row alignment!)
    (5.2, 3.6, 1.62, 0.06),
    (21.4, 6.8, 1.38, -0.07),
    (11.8, 13.4, 1.68, 0.05),
    (27.6, 16.2, 1.26, -0.06),
    (4.6, 22.8, 1.48, 0.04),
    (19.8, 26.2, 1.56, -0.05),
]

_SANDSTONE_WALL_FLAT_SEEDS: list[list[tuple[float, float, float, float]]] = [
    [(13.2, 9.6, 1.45, 0.06), (20.2, 21.0, 1.40, -0.05), (9.8, 19.4, 1.15, 0.04)],
    [(10.2, 14.8, 1.44, -0.04), (21.8, 12.6, 1.38, 0.07), (16.2, 22.6, 1.24, -0.03)],
    [(16.4, 15.6, 1.58, 0.06), (9.4, 10.6, 1.22, -0.05), (21.6, 21.8, 1.20, 0.04)],
]

_SANDSTONE_WALL_LAYERS: list[tuple[str, set[str], int]] = [
    ("strata_seams_and_outline", {"K", "O", "B", "S"}, 255),
    ("sedimentary_beds", {"M", "N", "A"}, 255),
    ("caprock_tables_and_rim", {"C", "L", "E"}, 255),
]


def _sandstone_wall_cap_32(
    inner_seeds: list[tuple[float, float, float, float]] | None = None,
) -> list[list[str]]:
    """Build staggered wind-planed horizontal sedimentary sandstone caprock benches."""
    cid, _cdx, _cdy = _voronoi_cells_32(
        _SANDSTONE_WALL_SEEDS,
        aniso_x=0.58,  # Horizontal bedding shelves without rigid 32px stripe rows
        aniso_y=1.52,
        warp_amp=1.55,
        warp_seed=8.5,
        inner_seeds=inner_seeds,
        inner_reach=3.6,
        edge_keep=4,
    )
    crevice, soft_seam, horiz_drop = _four_connected_crevices(cid, warp_seed=8.5, taper_thresh=-0.16)
    tile = make_grid(32, 32, "A")

    # Staggered bench reflectance per sandstone shelf (zero k=2 horizontal macro-wave!)
    bench_tone = ("C", "A", "A", "C", "N", "A", "C", "A", "N", "C", "A", "C")

    for y in range(32):
        yn = (y - 1) % 32
        ys = (y + 1) % 32
        for x in range(32):
            xw = (x - 1) % 32
            w_mod = torus_wave(x, y, 9.9)

            if crevice[y][x]:
                tile[y][x] = "S" if (horiz_drop[y][x] and w_mod > 0.28) else "M"
                continue

            if soft_seam[y][x]:
                tile[y][x] = "N"
                continue

            if horiz_drop[ys][x] and w_mod > 0.05:
                tile[y][x] = "L" if w_mod > 0.40 else "C"
                continue

            if crevice[yn][x] or crevice[y][xw]:
                tile[y][x] = "N"
                continue

            base = bench_tone[cid[y][x] % len(bench_tone)]
            if base == "A" and w_mod > 0.45:
                tile[y][x] = "C"
            elif base == "A" and w_mod < -0.45:
                tile[y][x] = "N"
            else:
                tile[y][x] = base

    return tile


def gen_terrain_sandstone_wall_smooth() -> list[dict[str, Any]]:
    roof_32 = _sandstone_wall_cap_32()

    def w_north(x: int) -> float:
        return 0.42 * sym_cos(x, 1) - 0.30 * sym_cos(x, 2) + 0.16 * sym_cos(x, 3)

    def w_south(x: int) -> float:
        # Wind-eroded horizontal mesa brow with gentle natural sweep
        return 0.44 * sym_cos(x, 1) - 0.30 * sym_cos(x, 2) + 0.20 * sym_cos(x, 3)

    def w_side(y: int) -> float:
        return 0.42 * sym_cos(y, 1) - 0.28 * sym_cos(y, 2) + 0.16 * sym_cos(y, 3)

    def shade_north(x: int, u_v: float, h_n: float) -> str:
        w_in = _quad_interior_weight(x)
        rim_dip = 0.36 * (-sym_cos(x, 2) + 0.45 * sym_cos(x, 3) + 0.55 * w_in * torus_wave(x, 1, 8.9))
        out_depth = 1.15 + max(0.0, rim_dip)
        if u_v < out_depth:
            return "O" if u_v < 1.15 else "B"
        frac = (u_v - out_depth) / max(1e-6, h_n - out_depth)
        is_crack = rim_dip > 0.38
        if frac < 0.44:
            return "C" if is_crack else ("E" if sym_cos(x, 1) > -0.15 else "L")
        if frac < 0.76:
            return "A" if is_crack else "C"
        return "N" if is_crack else "A"

    def shade_south(x: int, u_v: float, h_s: float) -> str:
        frac = (u_v - 0.5) / max(1e-6, h_s - 0.5)
        y_px = int(round(31.5 - u_v)) % 32
        w_in = _quad_interior_weight(x)
        dip = 0.036 * sym_cos(x, 1) - 0.022 * sym_cos(x, 2) + 0.028 * w_in * torus_wave(x, 22, 8.1)
        v_crack = (-0.75 * sym_cos(x, 2) + 0.50 * sym_cos(x, 3) + 0.65 * w_in * torus_wave(x, y_px, 9.2)) > 1.24
        band_pos = frac + dip

        if u_v < 1.20:
            return "O"
        if u_v < 2.20:
            return "S" if (not v_crack and sym_cos(x, 3) < -0.35) else "B"

        # Band 1: Lower shadowed sandstone base bed
        if band_pos < 0.31:
            if v_crack:
                return "B"
            return "M" if band_pos > 0.19 else "S"

        # Horizontal bedding groove 1
        if band_pos < 0.39:
            return "B" if v_crack else "S"

        # Band 2: Middle warm ochre sandstone bed
        if band_pos < 0.56:
            if v_crack:
                return "S"
            return "A" if band_pos > 0.47 else "N"

        # Horizontal recessed shale bedding seam 2
        if band_pos < 0.64:
            return "B" if v_crack else "S"

        # Band 3: Upper bright wind-scoured cap-sandstone stratum
        if band_pos < 0.80:
            if v_crack:
                return "M"
            return "C" if band_pos > 0.72 else "A"

        # Caprock overhang undercut shadow
        if frac < 0.87:
            return "B" if v_crack else "S"

        # Sunlit wind-planed horizontal caprock brow
        if v_crack:
            return "A"
        return "E" if sym_cos(x, 1) > -0.25 else "L"

    def shade_side(y: int, u_h: float, is_west: bool, h_side: float) -> str:
        w_in = _quad_interior_weight(y)
        rim_dip = 0.38 * (-sym_cos(y, 2) + 0.45 * sym_cos(y, 4) + 0.48 * w_in * torus_wave(2, y, 8.7))
        out_depth = 1.15 + max(0.0, rim_dip)
        if u_h < out_depth:
            if is_west:
                return "O" if u_h < 1.15 else "B"
            return "K" if u_h < 1.15 else "O"
        frac = (u_h - out_depth) / max(1e-6, h_side - out_depth)
        bed_notch = rim_dip > 0.36
        if is_west:
            if frac < 0.44:
                return "N" if bed_notch else "L"
            if frac < 0.76:
                return "A" if bed_notch else "C"
            return "N" if bed_notch else "A"
        if frac < 0.44:
            return "O" if bed_notch else "B"
        if frac < 0.76:
            return "B" if bed_notch else "S"
        return "S" if bed_notch else "M"

    def shade_nw_ne_corner(
        x: int, y: int, u_h: float, u_v: float, is_west: bool, h_side: float, h_n: float,
    ) -> str:
        if u_h < 1.25 or u_v < 1.25 or (u_h < 2.10 and u_v < 2.10):
            return "O" if is_west else "K"
        d = min((u_h - 1.25) / max(1e-6, h_side - 1.25), (u_v - 1.25) / max(1e-6, h_n - 1.25))
        if is_west:
            if d < 0.42:
                return "E"
            if d < 0.74:
                return "L"
            return "C"
        if d < 0.38:
            return "S" if u_h < u_v else "L"
        if d < 0.72:
            return "M" if u_h < u_v else "C"
        return "N" if u_h < u_v else "A"

    def shade_sw_se_corner(
        x: int, y: int, u_h: float, u_v: float, is_west: bool, h_side: float, h_s: float,
    ) -> str:
        if u_h < 1.25:
            return "O" if is_west else "K"
        if u_v < 1.20:
            return "O"
        if u_v < 2.20:
            return "B"
        frac_v = (u_v - 0.5) / max(1e-6, h_s - 0.5)
        frac_h = (u_h - 0.5) / max(1e-6, h_side - 0.5)
        if frac_v >= 0.87:
            return "E" if is_west else ("A" if frac_h < 0.52 else "C")
        if is_west:
            if frac_h < 0.44:
                if 0.31 <= frac_v < 0.39 or 0.56 <= frac_v < 0.64:
                    return "M"
                return "C" if frac_v > 0.64 else ("A" if frac_v > 0.39 else "N")
            return shade_south(x, u_v, h_s)
        if frac_h < 0.46:
            return "B" if frac_v < 0.58 else "S"
        if frac_h < 0.76:
            return "S" if frac_v < 0.64 else "M"
        return shade_south(x, u_v, h_s)

    master = _assemble_wall_strip(
        roof_32,
        north_wiggle=w_north,
        south_wiggle=w_south,
        side_wiggle=w_side,
        north_height=4.4,
        south_height=13.0,
        side_width=4.4,
        shade_north=shade_north,
        shade_south=shade_south,
        shade_side=shade_side,
        shade_nw_ne_corner=shade_nw_ne_corner,
        shade_sw_se_corner=shade_sw_se_corner,
    )
    layers = split_by_token_sets(master, _SANDSTONE_WALL_LAYERS)
    return [{"duration_ms": 200, "layers": layers}]


# ==============================================================================
# Flat Variants for Natural Wall Interiors (`flats` anti-wallpaper)
# ==============================================================================
def _wall_flat_specs(
    strip_id: str,
    stem: str,
    plain: list[list[str]],
    build: Callable[[list[tuple[float, float, float, float]]], list[list[str]]],
    seed_sets: list[list[tuple[float, float, float, float]]],
    layer_sets: list[tuple[str, set[str], int]],
    default_tint: str,
) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for n, seeds in enumerate(seed_sets, start=1):
        sid = f"{stem}_flat_{n}"
        tile = build(seeds)
        if flat_variant_ring_mismatch(plain, tile) != 0:
            raise ValueError(f"{sid}: outer band differs from {strip_id} block 4")
        if tile == plain:
            raise ValueError(f"{sid}: identical to {strip_id} block 4")
        layers = [
            lyr
            for lyr in split_by_token_sets(tile, layer_sets)
            if any(ch != "." for row in lyr["rows"] for ch in row)
        ]
        out.append(
            {
                "id": sid,
                "title": f"{strip_id} flat variant {n}",
                "element": "terrestrial",
                "category": "wall",
                "kind": "single",
                "flat_of": strip_id,
                "colorable": True,
                "require_top_light": False,
                "allow_multipart": False,
                "ase_relpath": f"assets/originals/art/terrestrial/{sid}.aseprite",
                "tag": "idle",
                "default_tint": default_tint,
                "citation": f"assets/originals/art/terrestrial/{sid}.aseprite (flat block 4 of {strip_id})",
                "description": (
                    f"32x32 alternative interior cap block for {strip_id}: "
                    "re-cut interior slabs, outer ring identical to block 4."
                ),
                "frames": [{"duration_ms": 200, "layers": layers}],
            }
        )
    return out


WALL_FLAT_SPRITES: list[dict[str, Any]] = [
    *_wall_flat_specs(
        "terrain_rock_wall_smooth",
        "terrain_rock_wall",
        _rock_wall_cap_32(),
        _rock_wall_cap_32,
        _ROCK_WALL_FLAT_SEEDS,
        _ROCK_WALL_LAYERS,
        "#5E626E",
    ),
    *_wall_flat_specs(
        "terrain_ice_wall_smooth",
        "terrain_ice_wall",
        _ice_wall_cap_32(),
        _ice_wall_cap_32,
        _ICE_WALL_FLAT_SEEDS,
        _ICE_WALL_LAYERS,
        "#D4EFF7",
    ),
    *_wall_flat_specs(
        "terrain_sandstone_wall_smooth",
        "terrain_sandstone_wall",
        _sandstone_wall_cap_32(),
        _sandstone_wall_cap_32,
        _SANDSTONE_WALL_FLAT_SEEDS,
        _SANDSTONE_WALL_LAYERS,
        "#D9C48F",
    ),
]


# ==============================================================================
# Exported Natural Wall Sprite Specs
# ==============================================================================
WALL_SPRITES: list[dict[str, Any]] = [
    {
        "id": "terrain_rock_wall_smooth",
        "title": "Natural Fractured Rock Wall (Generic Tintable 47-Junction Shell)",
        "element": "terrestrial",
        "category": "wall",
        "kind": "smooth_strip",
        "colorable": True,
        "require_top_light": True,
        "allow_multipart": False,
        "ase_relpath": "assets/originals/art/terrestrial/terrain_rock_wall_smooth.aseprite",
        "tag": "idle",
        "default_tint": "#5E626E",
        "citation": (
            "assets/originals/art/terrestrial/terrain_rock_wall_smooth.aseprite "
            "(ref: tgstation icons/turf/walls/rock_wall.dmi & mountain_wall.dmi)"
        ),
        "description": (
            "160x32 opaque 5-block natural rock wall shell with multi-scale 4-connected boulder cap, "
            "organic sunlit brow ridge, and 13px craggy vertical south rock face for runtime material tinting."
        ),
        "frames": gen_terrain_rock_wall_smooth(),
    },
    {
        "id": "terrain_ice_wall_smooth",
        "title": "Crystalline Faceted Glacial Ice Wall (Ice Override)",
        "element": "terrestrial",
        "category": "wall",
        "kind": "smooth_strip",
        "colorable": True,
        "require_top_light": True,
        "allow_multipart": False,
        "ase_relpath": "assets/originals/art/terrestrial/terrain_ice_wall_smooth.aseprite",
        "tag": "idle",
        "default_tint": "#D4EFF7",
        "citation": (
            "assets/originals/art/terrestrial/terrain_ice_wall_smooth.aseprite "
            "(ref: tgstation icons/turf/walls/icerock_wall.dmi & snow_wall.dmi)"
        ),
        "description": (
            "160x32 opaque 5-block crystalline ice wall shell with broad glassy cleavage facets, "
            "sparkling #FFFFFF/#EEEEEE brow ridges, and fluted translucent-feel glacial cliff face."
        ),
        "frames": gen_terrain_ice_wall_smooth(),
    },
    {
        "id": "terrain_sandstone_wall_smooth",
        "title": "Stratified Sedimentary Sandstone Wall (Sandstone Override)",
        "element": "terrestrial",
        "category": "wall",
        "kind": "smooth_strip",
        "colorable": True,
        "require_top_light": True,
        "allow_multipart": False,
        "ase_relpath": "assets/originals/art/terrestrial/terrain_sandstone_wall_smooth.aseprite",
        "tag": "idle",
        "default_tint": "#D9C48F",
        "citation": (
            "assets/originals/art/terrestrial/terrain_sandstone_wall_smooth.aseprite "
            "(ref: tgstation icons/turf/walls/red_rock.dmi & shale.dmi)"
        ),
        "description": (
            "160x32 opaque 5-block sedimentary sandstone wall shell with staggered wind-planed "
            "caprock benches and continuous banded horizontal canyon cliff strata."
        ),
        "frames": gen_terrain_sandstone_wall_smooth(),
    },
    *WALL_FLAT_SPRITES,
]
