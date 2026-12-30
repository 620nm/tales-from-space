"""Radiation shielding assets: lead box, lead sheet, lead wall (47 smooth junctions), lead shutter."""
from __future__ import annotations

from pathlib import Path
import sys
from typing import Any

_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

from common import (  # noqa: E402
    EMPTY_32,
    JUNCTIONS,
    P,
    build_smooth_wall_frame,
    make_layer,
    make_smooth_tags,
    place,
    rot90_cw,
)

# ==============================================================================
# 5. Lead Box (lead_box.aseprite) — 3/4-fixture, 2 frames
#    Heavy bolted lead-lined containment box for radioactive sources.
#    Tags: closed(f1), open(f2)
# ==============================================================================
LEAD_BOX_LEGEND = {
    "o": P["M1"],   # lead outline
    "d": P["M2"],   # deep interior / shadow
    "m": P["M3"],   # dark lead
    "l": P["M4"],   # mid lead
    "p": P["M5"],   # lead body light
    "h": P["M6"],   # top face lead highlight
    "H": P["M7"],   # lid specular edge
    "s": P["S6"],   # steel clasp highlight
    "S": P["S7"],   # clasp bright
    "b": P["EY1"],  # hazard badge border
    "y": P["EY2"],  # hazard yellow dark
    "Y": P["EY3"],  # hazard yellow mid
    "E": P["EY4"],  # hazard yellow bright
}

# Closed 22x18 heavy bolted lead case at (5, 7)
LEAD_BOX_CLOSED = place(5, 7, [
    "......oooooooooo......",
    ".....oHhhsssshhHo.....",
    "..ooooHHhhhhhhHHoooo..",
    ".oHHHHHHHHHHHHHHHHHHo.",
    ".oHhhhhhhhhhhhhhhhhHo.",
    "oHhhpppppEEEEppppphhHo",
    "oHhppppEEooooEEpppphHo",
    "oHhppppEooEEooEpppphHo",
    "oHhppppEEEooEEEpppphHo",
    "oHhppppYYYYYYYYpppphHo",
    "ooooooooSsoosSoooooooo",
    "omllllllSsoosSllllllmo",
    "omllllllmmllmmllllllmo",
    "omllmmllllllmmllmmllmo",
    "omllllllmmmmllllllmlmo",
    "odmmmmmmmmmmmmmmmmmmmo",
    ".oddddddddddddddddddo.",
    "..oooooooooooooooooo..",
])

# Open 22x23 lead box at (5, 3): thick hinged lid swung up, deep dark lead-lined recess
LEAD_BOX_OPEN = place(5, 3, [
    "..oooooooooooooooooo..",
    ".oHHHHHHHHHHHHHHHHHHo.",
    ".oHhhhhhhhhhhhhhhhhHo.",
    ".oHhhpppppppppppphhHo.",
    ".oHhhpddddddddddphhHo.",
    ".oHhhpddddddddddphhHo.",
    ".oHhhpddddddddddphhHo.",
    ".oHhhpppppppppppphhHo.",
    "ooHhhhhhhhhhhhhhhhhHoo",
    "oHhhppoooooooooopphhHo",
    "oHhpooddddddddddoophHo",
    "oHhpoodmddddddmdoophHo",
    "oHhpooddddddddddoophHo",
    "oHhpooddddddddddoophHo",
    "oHhhppoooooooooopphhHo",
    "ooooooooSsoosSoooooooo",
    "omllllllSsoosSllllllmo",
    "omllEYEYllllllEYEYllmo",
    "omllYEYEllllllYEYEllmo",
    "omllllllllllllllllllmo",
    "odmmmmmmmmmmmmmmmmmmmo",
    ".oddddddddddddddddddo.",
    "..oooooooooooooooooo..",
])

LEAD_BOX_SPEC: dict[str, Any] = {
    "name": "lead_box",
    "title": "Lead-Lined Box",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 2,
    "frame_durations_ms": [100, 100],
    "tags": [
        {"name": "closed", "from": 1, "to": 1},
        {"name": "open", "from": 2, "to": 2},
    ],
    "layers": [
        make_layer("box", True, LEAD_BOX_LEGEND, [LEAD_BOX_CLOSED, LEAD_BOX_OPEN]),
    ],
}

# ==============================================================================
# 6. Lead Sheet (lead_sheet.aseprite) — 3/4-fixture, 9 frames
#    Dense matte dark-slate stacked lead sheets (visually distinct from bright metal/titanium).
#    Tags: idle(f1), held_l-{s,n,e,w}(f2..f5), held_r-{s,n,e,w}(f6..f9)
# ==============================================================================
LEAD_SHEET_LEGEND = {
    "o": P["M1"],
    "d": P["M2"],
    "m": P["M3"],
    "l": P["M4"],
    "p": P["M5"],
    "h": P["M6"],
    "H": P["M7"],
    "s": P["S6"],
}

# 20x18 crisp 3/4 stacked rectangular heavy lead sheets centered at (6, 7)
LEAD_SHEET_ITEM = place(6, 7, [
    "....oooooooooooooooo",
    "...oHHHHHHHHHHHHHHHo",
    "..oHHhhhhppppppphhHo",
    "..oHhhppppphhhpppph.",
    ".oHHhppppphhhppppHo.",
    ".oHhppppphhhppppHpo.",
    ".oHhpppppppppppHppo.",
    "oHHpppllllllllHpppo.",
    "oHpppllllllllHppppo.",
    "oHplllllllllHppppoo.",
    "oHpllllllllHppppommo",
    "oHpmmmmmmmHppppommmo",
    "oooooooooooooooooomo",
    "oHppppppppppppppHmoo",
    "omllllllllllllllmooo",
    "odmmmmmmmmmmmmmmmo..",
    ".oddddddddddddddo...",
    "..oooooooooooooo....",
])
# Clean closed outline on row 3 (no open right corner):
LEAD_SHEET_ITEM = place(6, 7, [
    "....oooooooooooooooo",
    "...oHHHHHHHHHHHHHHHo",
    "..oHHhhhhppppppphHHo",
    "..oHhhppppphhhppphHo",
    ".oHHhppppphhhpppphHo",
    ".oHhppppphhhppppphHo",
    ".oHhppppppppppppphHo",
    "oHHpppllllllllppphHo",
    "oHpppllllllllpppppHo",
    "oHplllllllllppppppmo",
    "oHpllllllllpppppplmo",
    "oHpmmmmmmmpppppppmmo",
    "oooooooooooooooooomo",
    "oHppppppppppppppHmoo",
    "omllllllllllllllmooo",
    "odmmmmmmmmmmmmmmmo..",
    ".oddddddddddddddo...",
    "..oooooooooooooo....",
])

_HELD_LEAD = [
    ".oooooo.",
    "oHHhhHHo",
    "oHppppHo",
    "oHllllHo",
    "ommmmmmo",
    ".oooooo.",
]
LEAD_HELD_LS = place(18, 17, _HELD_LEAD)
LEAD_HELD_LN = place(5, 17, _HELD_LEAD)
LEAD_HELD_LE = place(16, 17, _HELD_LEAD)
LEAD_HELD_LW = place(13, 17, _HELD_LEAD)

LEAD_HELD_RS = place(5, 17, _HELD_LEAD)
LEAD_HELD_RN = place(18, 17, _HELD_LEAD)
LEAD_HELD_RE = place(9, 17, _HELD_LEAD)
LEAD_HELD_RW = place(7, 17, _HELD_LEAD)

LEAD_SHEET_SPEC: dict[str, Any] = {
    "name": "lead_sheet",
    "title": "Lead Sheet",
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
            LEAD_SHEET_LEGEND,
            [
                LEAD_SHEET_ITEM,
                LEAD_HELD_LS, LEAD_HELD_LN, LEAD_HELD_LE, LEAD_HELD_LW,
                LEAD_HELD_RS, LEAD_HELD_RN, LEAD_HELD_RE, LEAD_HELD_RW,
            ],
        ),
    ],
}

# ==============================================================================
# 7a. Lead-Lined Wall (lead_wall.aseprite) — planar-turf, 47 smooth junctions
#     Heavy matte dark lead armor bulkhead with subtle yellow-lead radiation bar mark.
#     Tags: "0", "1", ..., "255" (all 47 reachable tgstation JUNCTIONS)
# ==============================================================================
LEAD_WALL_LEGEND = {
    "o": P["M1"],
    "d": P["M2"],
    "m": P["M3"],
    "f": P["M4"],
    "l": P["M5"],
    "h": P["M6"],
    "r": P["S6"],
    "y": P["EY2"],
}

LEAD_WALL_FRAMES = [
    build_smooth_wall_frame(
        j,
        outline="o",
        dark="d",
        mid="m",
        field="f",
        light="l",
        hi="h",
        rivet="r",
        accent="y",
    )
    for j in JUNCTIONS
]

LEAD_WALL_SPEC: dict[str, Any] = {
    "name": "lead_wall",
    "title": "Lead-Lined Wall",
    "profile": "planar-turf",
    "width": 32,
    "height": 32,
    "frame_count": len(JUNCTIONS),
    "frame_durations_ms": [100] * len(JUNCTIONS),
    "tags": make_smooth_tags(),
    "layers": [
        make_layer("wall", True, LEAD_WALL_LEGEND, LEAD_WALL_FRAMES),
    ],
}

# ==============================================================================
# 7b. Lead-Lined Radiation Shutter (lead_shutter.aseprite) — planar-turf, 40 frames
#     Heavy ribbed lead shutter with bold radiation trefoil hazard plate.
#     4 directions (s, n, e, w) x (closed 1f, open 1f, opening 4f, closing 4f)
# ==============================================================================
SHUTTER_LEGEND = {
    "o": P["M1"],
    "d": P["M2"],
    "m": P["M3"],
    "l": P["M4"],
    "p": P["M5"],
    "h": P["M6"],
    "s": P["S5"],
    "S": P["S6"],
    "y": P["EY2"],
    "Y": P["EY3"],
    "H": P["EY4"],
    "k": P["RB1"],
}

# Bi-parting heavy radiation shutter: upper half retracts UP into top housing and lower half
# retracts DOWN into bottom housing symmetrically so planar-turf overhead luma stays balanced.
def _build_shutter_ns(retract_steps: int) -> list[str]:
    """Build an N/S-oriented bi-parting shutter with `retract_steps` in 0..5 (0=closed, 5=open)."""
    g = [["."] * 32 for _ in range(32)]
    # Top and bottom header rails (always present, balanced top/bottom luma)
    for x in range(32):
        g[0][x] = "o"
        g[1][x] = "p" if x % 8 not in (0, 7) else "l"
        g[2][x] = "l"
        g[3][x] = "d"
        g[28][x] = "d"
        g[29][x] = "l"
        g[30][x] = "p" if x % 8 not in (0, 7) else "l"
        g[31][x] = "o"
    # Side vertical guide tracks (2px left & right)
    for y in range(4, 28):
        g[y][0] = "o"
        g[y][1] = "m"
        g[y][30] = "m"
        g[y][31] = "o"

    if retract_steps >= 5:
        return ["".join(r) for r in g]

    # Full closed slat artwork (rows 4..27, x=2..29, 28x24 — upper 12 rows + lower 12 rows)
    slat_rows = [
        "mmmmmmmmmmmmmmmmmmmmmmmmmmmm",  # 0  (y=4)
        "HYYYYYYYYYYYYYYYYYYYYYYYYYYH",  # 1
        "HYYYYYYYYYYYYYYYYYYYYYYYYYYH",  # 2
        "yYYYYYYYYYYYYYYYYYYYYYYYYYYy",  # 3
        "HYYYYYYYYkkYYYYYYkkYYYYYYYYH",  # 4  trefoil top lobes
        "HYYYYYYYkkkkYYYYkkkkYYYYYYYH",  # 5
        "yYYYYYYkkkkkkYYkkkkkkYYYYYYy",  # 6
        "HYYYYYYkkkkkkYYkkkkkkYYYYYYH",  # 7
        "HYYYYYYYkkkkYYYYkkkkYYYYYYYH",  # 8
        "yYYYYYYYYYYYYkkYYYYYYYYYYYYy",  # 9  trefoil hub top
        "HYYYYYYYYYYYkkkkYYYYYYYYYYYH",  # 10
        "pppppppppppppppppppppppppppp",  # 11 upper leaf meeting edge
        "pppppppppppppppppppppppppppp",  # 12 lower leaf meeting edge
        "HYYYYYYYYYYYkkkkYYYYYYYYYYYH",  # 13 trefoil hub bottom
        "yYYYYYYYYYYYYkkYYYYYYYYYYYYy",  # 14
        "HYYYYYYYYYYkkkkkkYYYYYYYYYYH",  # 15 trefoil bottom lobe
        "HYYYYYYYYYkkkkkkkkYYYYYYYYYH",  # 16
        "yYYYYYYYYYkkkkkkkkYYYYYYYYYy",  # 17
        "HYYYYYYYYYYkkkkkkYYYYYYYYYYH",  # 18
        "HYYYYYYYYYYYkkkkYYYYYYYYYYYH",  # 19
        "yYYYYYYYYYYYYYYYYYYYYYYYYYYy",  # 20
        "HYYYYYYYYYYYYYYYYYYYYYYYYYYH",  # 21
        "HYYYYYYYYYYYYYYYYYYYYYYYYYYH",  # 22
        "mmmmmmmmmmmmmmmmmmmmmmmmmmmm",  # 23 (y=27)
    ]
    # Half-leaf visible height: 12, 9, 7, 4, 2 rows per half
    half_vis = [12, 9, 7, 4, 2][retract_steps]
    # Upper half slides up into y=4..(4 + half_vis - 1)
    for dy in range(half_vis):
        row = slat_rows[12 - half_vis + dy]
        for dx, ch in enumerate(row):
            g[4 + dy][2 + dx] = ch
    # Lower half slides down into (28 - half_vis)..27
    for dy in range(half_vis):
        row = slat_rows[12 + dy]
        for dx, ch in enumerate(row):
            g[28 - half_vis + dy][2 + dx] = ch
    return ["".join(r) for r in g]


SHUTTER_NS_CLOSED = _build_shutter_ns(0)
SHUTTER_NS_OPEN = _build_shutter_ns(5)
SHUTTER_NS_OPENING = [_build_shutter_ns(s) for s in (1, 2, 3, 4)]
SHUTTER_NS_CLOSING = [_build_shutter_ns(s) for s in (4, 3, 2, 1)]

# East/West orientation: 90-degree rotated shutter tracks & slats (planar-turf balanced!)
SHUTTER_EW_CLOSED = rot90_cw(SHUTTER_NS_CLOSED)
SHUTTER_EW_OPEN = rot90_cw(SHUTTER_NS_OPEN)
SHUTTER_EW_OPENING = [rot90_cw(fr) for fr in SHUTTER_NS_OPENING]
SHUTTER_EW_CLOSING = [rot90_cw(fr) for fr in SHUTTER_NS_CLOSING]

# Assemble 40 frames: for each dir in (s, n, e, w): closed(1), open(1), opening(4), closing(4)
_shutter_frames: list[list[str]] = []
_shutter_tags: list[dict[str, Any]] = []
_shutter_durs: list[int] = []

for d, cl, op, opn, cls in (
    ("s", SHUTTER_NS_CLOSED, SHUTTER_NS_OPEN, SHUTTER_NS_OPENING, SHUTTER_NS_CLOSING),
    ("n", SHUTTER_NS_CLOSED, SHUTTER_NS_OPEN, SHUTTER_NS_OPENING, SHUTTER_NS_CLOSING),
    ("e", SHUTTER_EW_CLOSED, SHUTTER_EW_OPEN, SHUTTER_EW_OPENING, SHUTTER_EW_CLOSING),
    ("w", SHUTTER_EW_CLOSED, SHUTTER_EW_OPEN, SHUTTER_EW_OPENING, SHUTTER_EW_CLOSING),
):
    f0 = len(_shutter_frames) + 1
    _shutter_frames.append(cl)
    _shutter_durs.append(100)
    _shutter_tags.append({"name": f"closed-{d}", "from": f0, "to": f0})

    f1 = len(_shutter_frames) + 1
    _shutter_frames.append(op)
    _shutter_durs.append(100)
    _shutter_tags.append({"name": f"open-{d}", "from": f1, "to": f1})

    f2 = len(_shutter_frames) + 1
    _shutter_frames.extend(opn)
    _shutter_durs.extend([200] * 4)
    _shutter_tags.append({"name": f"opening-{d}", "from": f2, "to": f2 + 3, "direction": "forward"})

    f3 = len(_shutter_frames) + 1
    _shutter_frames.extend(cls)
    _shutter_durs.extend([200] * 4)
    _shutter_tags.append({"name": f"closing-{d}", "from": f3, "to": f3 + 3, "direction": "forward"})

LEAD_SHUTTER_SPEC: dict[str, Any] = {
    "name": "lead_shutter",
    "title": "Lead-Lined Radiation Shutter",
    "profile": "planar-turf",
    "width": 32,
    "height": 32,
    "frame_count": len(_shutter_frames),
    "frame_durations_ms": _shutter_durs,
    "tags": _shutter_tags,
    "layers": [
        make_layer("shutter", True, SHUTTER_LEGEND, _shutter_frames),
    ],
}

SPRITES: list[dict[str, Any]] = [
    LEAD_BOX_SPEC,
    LEAD_SHEET_SPEC,
    LEAD_WALL_SPEC,
    LEAD_SHUTTER_SPEC,
]
