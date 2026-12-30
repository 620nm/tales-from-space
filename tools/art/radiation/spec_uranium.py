"""Uranium material & construction set: ore, sheet, smooth wall, floor, airlock door, smooth/dir window.

Uses muted mineral-metallic Service Green (`SG1..SG5`) + Structure Steel (`S1..S7`)
patina rather than cartoon neon slime, keeping high readability in Rec.709 greyscale.
"""
from __future__ import annotations

from pathlib import Path
import sys
from typing import Any

_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

from common import (  # noqa: E402
    JUNCTIONS,
    P,
    build_smooth_wall_frame,
    build_smooth_window_frame,
    make_layer,
    make_smooth_tags,
    place,
)

# ==============================================================================
# 9a. Uranium Ore (uranium_ore.aseprite) — 3/4-fixture, 1 frame
#     Pitchblende / uraninite rock chunk shot through with metallic green veins.
# ==============================================================================
ORE_LEGEND = {
    "o": P["S1"],
    "d": P["S2"],
    "m": P["S3"],
    "l": P["S4"],
    "h": P["S5"],
    "k": P["SG1"],
    "g": P["SG2"],
    "G": P["SG3"],
    "L": P["SG4"],
    "H": P["SG5"],
}

URANIUM_ORE_ROWS = place(7, 9, [
    ".....oooooo.......",
    "...oohllllhoo.....",
    "..ohlLLHHllhhooo..",
    ".ohlLHHGGllhhllho.",
    ".ohllGGggmllLHHlo.",
    "oollmmggmmmlHHGmo.",
    "omlmmmmllmmGggmmdo",
    "ommmLHHlmmmmmmdddo",
    "odmmHHGGmmdmLLGddo",
    ".odmgGGgdddmGGgddo",
    ".odddggddddmggddo.",
    "..odddddddddddddo.",
    "...oooodddddoooo..",
    ".......ooooo......",
])

URANIUM_ORE_SPEC: dict[str, Any] = {
    "name": "uranium_ore",
    "title": "Uranium Ore",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 1,
    "frame_durations_ms": [100],
    "tags": [{"name": "idle", "from": 1, "to": 1}],
    "layers": [make_layer("ore", False, ORE_LEGEND, [URANIUM_ORE_ROWS])],
}

# ==============================================================================
# 9b. Uranium Sheet (uranium_sheet.aseprite) — 3/4-fixture, 9 frames
#     Refined heavy metallic uranium sheets + held L/R 4-dir.
# ==============================================================================
URANIUM_SHEET_LEGEND = {
    "o": P["SG1"],
    "d": P["SG2"],
    "m": P["SG3"],
    "l": P["SG4"],
    "h": P["SG5"],
    "s": P["S7"],
}

# 20x18 crisp 3/4 stacked rectangular refined metallic uranium sheets centered at (6, 7)
URANIUM_SHEET_ITEM = place(6, 7, [
    "....oooooooooooooooo",
    "...ohhhhhhsshhhhhhho",
    "..ohhllllsshhllllhho",
    "..ohlllsshhllllllhho",
    ".ohhllsshhlllllllhho",
    ".ohllsshhllllllllhho",
    ".ohllllllllllllllhho",
    "ohhllmmmmmmmmllllhho",
    "ohllmmmmmmmmllllllho",
    "ohlmmmmmmmmlllllllmo",
    "ohlmmmmmmmlllllllmdo",
    "ohmdmmmmmmlllllllmdo",
    "oooooooooooooooooodo",
    "ohllllllllllllllhdoo",
    "ommmmmmmmmmmmmmmmooo",
    "oddddddddddddddddo..",
    ".oddddddddddddddo...",
    "..oooooooooooooo....",
])

_HELD_URANIUM = [
    ".oooooo.",
    "ohhhhsho",
    "ollllllo",
    "ommmmmmo",
    "oddddddo",
    ".oooooo.",
]
URANIUM_HELD_LS = place(18, 17, _HELD_URANIUM)
URANIUM_HELD_LN = place(5, 17, _HELD_URANIUM)
URANIUM_HELD_LE = place(16, 17, _HELD_URANIUM)
URANIUM_HELD_LW = place(13, 17, _HELD_URANIUM)

URANIUM_HELD_RS = place(5, 17, _HELD_URANIUM)
URANIUM_HELD_RN = place(18, 17, _HELD_URANIUM)
URANIUM_HELD_RE = place(9, 17, _HELD_URANIUM)
URANIUM_HELD_RW = place(7, 17, _HELD_URANIUM)

URANIUM_SHEET_SPEC: dict[str, Any] = {
    "name": "uranium_sheet",
    "title": "Uranium Sheet",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 9,
    "frame_durations_ms": [100] * 9,
    "tags": [
        {"name": "idle", "from": 1, "to": 1},
        {"name": "held_l-s", "from": 2, "to": 2},
        {"name": "held_l-n", "from": 3, "to": 3},
        {"name": "held_l-e", "from": 4, "to": 4},
        {"name": "held_l-w", "from": 5, "to": 5},
        {"name": "held_r-s", "from": 6, "to": 6},
        {"name": "held_r-n", "from": 7, "to": 7},
        {"name": "held_r-e", "from": 8, "to": 8},
        {"name": "held_r-w", "from": 9, "to": 9},
    ],
    "layers": [
        make_layer(
            "sheet",
            True,
            URANIUM_SHEET_LEGEND,
            [
                URANIUM_SHEET_ITEM,
                URANIUM_HELD_LS, URANIUM_HELD_LN, URANIUM_HELD_LE, URANIUM_HELD_LW,
                URANIUM_HELD_RS, URANIUM_HELD_RN, URANIUM_HELD_RE, URANIUM_HELD_RW,
            ],
        ),
    ],
}

# ==============================================================================
# 9c. Uranium Wall (uranium_wall.aseprite) — planar-turf, 47 smooth junctions
# ==============================================================================
URANIUM_WALL_LEGEND = {
    "o": P["SG1"],
    "d": P["CC2"],  # deep muted uranium-steel shadow
    "m": P["SG2"],  # dark olive uranium bevel
    "f": P["CC3"],  # muted metallic uranium field (matches tg dark uranium wall)
    "l": P["SG3"],  # uranium mid-highlight bevel
    "h": P["SG4"],  # corner specular highlight
    "r": P["S5"],   # steel corner rivet
}

URANIUM_WALL_FRAMES = [
    build_smooth_wall_frame(
        j,
        outline="o",
        dark="d",
        mid="m",
        field="f",
        light="l",
        hi="h",
        rivet="r",
        accent=None,
    )
    for j in JUNCTIONS
]

URANIUM_WALL_SPEC: dict[str, Any] = {
    "name": "uranium_wall",
    "title": "Uranium Wall",
    "profile": "planar-turf",
    "width": 32,
    "height": 32,
    "frame_count": len(JUNCTIONS),
    "frame_durations_ms": [100] * len(JUNCTIONS),
    "tags": make_smooth_tags(),
    "layers": [make_layer("wall", True, URANIUM_WALL_LEGEND, URANIUM_WALL_FRAMES)],
}

# ==============================================================================
# 9d. Uranium Floor (uranium_floor.aseprite) — planar-turf, 1 frame
#     32x32 beveled 2x2 interlocking uranium deck plating (balanced overhead luma).
# ==============================================================================
URANIUM_FLOOR_LEGEND = {
    "o": P["SG1"],
    "d": P["SG2"],
    "m": P["SG3"],
    "l": P["SG4"],
    "h": P["SG5"],
}

def _build_uranium_floor() -> list[str]:
    """Build a 32x32 tiled 2x2 quadrant beveled uranium deck floor (zero dithering)."""
    g = [["m"] * 32 for _ in range(32)]
    for qy in (0, 16):
        for qx in (0, 16):
            for dy in range(16):
                for dx in range(16):
                    x, y = qx + dx, qy + dy
                    if dx == 0 or dy == 0:
                        g[y][x] = "o"
                    elif dx == 15 or dy == 15:
                        g[y][x] = "d"
                    elif dy == 1 or dx == 1:
                        g[y][x] = "l"
                    elif 4 <= dx <= 11 and 4 <= dy <= 11:
                        if dy == 4 or dx == 4:
                            g[y][x] = "l"
                        elif dy == 11 or dx == 11:
                            g[y][x] = "d"
                        elif dy in (6, 9) and 6 <= dx <= 9:
                            # Crisp solid raised industrial tread bars (no checkerboard dithering)
                            g[y][x] = "h" if dy == 6 else "l"
                        elif dy in (7, 10) and 6 <= dx <= 9:
                            g[y][x] = "d"
                        else:
                            g[y][x] = "m"
    return ["".join(r) for r in g]

URANIUM_FLOOR_SPEC: dict[str, Any] = {
    "name": "uranium_floor",
    "title": "Uranium Floor",
    "profile": "planar-turf",
    "width": 32,
    "height": 32,
    "frame_count": 1,
    "frame_durations_ms": [100],
    "tags": [{"name": "idle", "from": 1, "to": 1}],
    "layers": [make_layer("floor", False, URANIUM_FLOOR_LEGEND, [_build_uranium_floor()])],
}

# ==============================================================================
# 9e. Uranium Door (uranium_door.aseprite) — planar-turf, 14 frames
#     Heavy split-leaf uranium airlock door: closed(1), open(1), opening(6), closing(6)
# ==============================================================================
URANIUM_DOOR_LEGEND = {
    "o": P["M1"],
    "s": P["S3"],
    "S": P["S5"],
    "H": P["S6"],
    "k": P["SG1"],
    "d": P["SG2"],
    "m": P["SG3"],
    "l": P["SG4"],
    "h": P["SG5"],
    "g": P["SIG_G"],
    "c": P["SIG_C"],
}

def _build_uranium_door(open_px: int, status_tok: str = "g") -> list[str]:
    """Build split-leaf uranium door where each leaf retracts outward by `open_px` (0..12)."""
    g = [["."] * 32 for _ in range(32)]
    # Top and bottom heavy steel doorframe headers (3px each)
    for x in range(32):
        g[0][x] = "o"
        g[1][x] = "H" if 2 <= x <= 29 else "S"
        g[2][x] = "s"
        g[29][x] = "s"
        g[30][x] = "S"
        g[31][x] = "o"
    # Left and right recessed jambs (3px each)
    for y in range(3, 29):
        g[y][0] = "o"
        g[y][1] = "S"
        g[y][2] = "o"
        g[y][29] = "o"
        g[y][30] = "S"
        g[y][31] = "o"

    # Left leaf originally spans x=3..15 (width 13); right leaf x=16..28 (width 13).
    # Retract left leaf left by open_px, right leaf right by open_px, clipping to x=3..28.
    def leaf_pixel(lx: int, y: int, is_right: bool) -> str:
        # lx in 0..12 from outer edge toward center seam (12 is center meeting edge)
        if y == 3 or y == 28:
            return "k"
        if lx == 12:
            return "o"
        if lx == 0:
            return "k"
        if lx == 11:
            return "H" if y in (14, 15, 16, 17) else "d"
        # Status light strip near center seam on right leaf
        if is_right and lx in (9, 10) and y in (14, 15):
            return status_tok
        # Recessed armored uranium panel window (symmetrical upper/lower plates for balanced luma)
        if 3 <= lx <= 8 and 6 <= y <= 25:
            if y in (6, 25) or lx in (3, 8):
                return "l" if (y == 6 or lx == 3) else "d"
            if 14 <= y <= 17:
                return "d" if y in (14, 17) else "l"
            return "m"
        return "m" if (y in (4, 5, 26, 27)) else "l"

    for y in range(3, 29):
        for lx in range(13):
            x_l = 3 + lx - open_px
            if 3 <= x_l <= 15:
                g[y][x_l] = leaf_pixel(lx, y, False)
            x_r = 28 - lx + open_px
            if 16 <= x_r <= 28:
                g[y][x_r] = leaf_pixel(lx, y, True)

    return ["".join(r) for r in g]

DOOR_CLOSED = _build_uranium_door(0, "g")
DOOR_OPEN = _build_uranium_door(13, "g")
DOOR_OPENING = [_build_uranium_door(p, "c") for p in (2, 4, 6, 8, 10, 12)]
DOOR_CLOSING = [_build_uranium_door(p, "c") for p in (12, 10, 8, 6, 4, 2)]

URANIUM_DOOR_SPEC: dict[str, Any] = {
    "name": "uranium_door",
    "title": "Uranium Airlock Door",
    "profile": "planar-turf",
    "width": 32,
    "height": 32,
    "frame_count": 14,
    "frame_durations_ms": [100] * 14,
    "tags": [
        {"name": "closed", "from": 1, "to": 1},
        {"name": "open", "from": 2, "to": 2},
        {"name": "opening", "from": 3, "to": 8, "direction": "forward"},
        {"name": "closing", "from": 9, "to": 14, "direction": "forward"},
    ],
    "layers": [
        make_layer(
            "door",
            True,
            URANIUM_DOOR_LEGEND,
            [DOOR_CLOSED, DOOR_OPEN] + DOOR_OPENING + DOOR_CLOSING,
        ),
    ],
}

# ==============================================================================
# 9f. Uranium Window (uranium_window.aseprite) — planar-turf, 47 smooth junctions
#     Translucent uranium-tinted silicate glass pane in dark uranium-steel mullion.
#     All RGBs are exact tales-from-space.gpl swatches with partial alpha on glass!
# ==============================================================================
URANIUM_WIN_LEGEND = {
    "o": P["SG2"],
    "d": P["SG2"],
    "m": P["SG3"],
    "l": P["SG4"],
    "a": f"{P['SG3']}90",  # translucent dark uranium glass
    "g": f"{P['SG4']}98",  # translucent mid uranium glass
    "L": f"{P['SG5']}B0",  # translucent bright uranium glass
    "s": f"{P['NW']}C8",   # specular glass reflection streak
}

URANIUM_WIN_FRAMES = [
    build_smooth_window_frame(
        j,
        outline="o",
        frame_d="d",
        frame_m="m",
        frame_l="l",
        glass_d="a",
        glass_m="g",
        glass_l="L",
        shine="s",
    )
    for j in JUNCTIONS
]

URANIUM_WINDOW_SPEC: dict[str, Any] = {
    "name": "uranium_window",
    "title": "Uranium Window",
    "profile": "planar-turf",
    "width": 32,
    "height": 32,
    "frame_count": len(JUNCTIONS),
    "frame_durations_ms": [100] * len(JUNCTIONS),
    "tags": make_smooth_tags(),
    "layers": [make_layer("window", True, URANIUM_WIN_LEGEND, URANIUM_WIN_FRAMES)],
}

# Directional edge uranium window panes (uranium_window_dir.aseprite, 4 dirs: s, n, e, w)
# Balanced top/bottom edge mullions so planar-turf overhead luma stays within <= 12.
_WIN_DIR_H_BAND = [
    "oooooooooooooooooooooooooooooooo",
    "ommmmmmmmmmmmmmmmmmmmmmmmmmmmmmo",
    "ogggggssggggggggggggggssgggggggo",
    "oggggssLLggggggggggggssLLggggggo",
    "ogggssLLggggggggggggssLLgggggggo",
    "ogggggLLggggggggggggggLLgggggggo",
    "ommmmmmmmmmmmmmmmmmmmmmmmmmmmmmo",
    "oooooooooooooooooooooooooooooooo",
]
_WIN_DIR_S = place(0, 24, _WIN_DIR_H_BAND)
_WIN_DIR_N = place(0, 0, _WIN_DIR_H_BAND)
_WIN_DIR_E = place(25, 0, [
    "ooooooo",
    "ommmmmo",
    "oggssgo",
    "ogssLgo",
    "ogssLgo",
    "ogggLgo",
    "ogggggo",
    "ogggggo",
    "ogggggo",
    "ogggggo",
    "ogggggo",
    "ogggggo",
    "oggssgo",
    "ogssLgo",
    "ogssLgo",
    "ogggLgo",
    "ogggggo",
    "ogggggo",
    "ogggggo",
    "ogggggo",
    "ogggggo",
    "ogggggo",
    "oggssgo",
    "ogssLgo",
    "ogssLgo",
    "ogggLgo",
    "ogggggo",
    "ogggggo",
    "oggssgo",
    "ogssLgo",
    "ommmmmo",
    "ooooooo",
])
_WIN_DIR_W = place(0, 0, [r[25:] for r in _WIN_DIR_E])

URANIUM_WINDOW_DIR_SPEC: dict[str, Any] = {
    "name": "uranium_window_dir",
    "title": "Directional Uranium Window",
    "profile": "planar-turf",
    "width": 32,
    "height": 32,
    "frame_count": 4,
    "frame_durations_ms": [100] * 4,
    "tags": [
        {"name": "uranium-s", "from": 1, "to": 1},
        {"name": "uranium-n", "from": 2, "to": 2},
        {"name": "uranium-e", "from": 3, "to": 3},
        {"name": "uranium-w", "from": 4, "to": 4},
    ],
    "layers": [
        make_layer("pane", True, URANIUM_WIN_LEGEND, [_WIN_DIR_S, _WIN_DIR_N, _WIN_DIR_E, _WIN_DIR_W]),
    ],
}

SPRITES: list[dict[str, Any]] = [
    URANIUM_ORE_SPEC,
    URANIUM_SHEET_SPEC,
    URANIUM_WALL_SPEC,
    URANIUM_FLOOR_SPEC,
    URANIUM_DOOR_SPEC,
    URANIUM_WINDOW_SPEC,
    URANIUM_WINDOW_DIR_SPEC,
]
