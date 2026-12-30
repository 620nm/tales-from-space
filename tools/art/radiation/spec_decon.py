"""Decontamination shower: 4-dir wall-mounted fixture with animated 4-frame water spray.

Uses `wallmount` profile (NO hard dark outer outlines on perimeter!) and static fixture
housing invariant (0 fixture pixels move while spray animates).
"""
from __future__ import annotations

from pathlib import Path
import sys
from typing import Any

_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

from common import EMPTY_32, P, flip_x_32, make_layer, place  # noqa: E402

# Strictly NO hard_dark_outer_hexes on perimeter (only step 2+ bevels!).
FIXTURE_LEGEND = {
    "2": P["S2"],   # shadow bevel
    "3": P["S3"],   # dark chrome
    "4": P["S4"],   # mid steel
    "5": P["S5"],   # pipe mid
    "6": P["S6"],   # brushed highlight
    "7": P["S7"],   # bright chrome
    "8": P["S8"],   # top specular
    "y": P["EY2"],  # decon valve yellow shadow
    "Y": P["EY3"],  # decon valve yellow mid
    "H": P["EY4"],  # decon valve yellow bright
    "r": P["FR3"],  # hot valve pip
    "b": P["CB4"],  # cold valve pip
}

WATER_LEGEND = {
    "w": P["MB2"],  # deep cool water jet
    "c": P["MB3"],  # mid spray streak
    "h": P["MB4"],  # light spray highlight
    "g": P["G1"],   # muted floor splash
}

# South-facing shower (mounted on north wall, pipe projecting south into tile)
# x=12..19, y=0..15
SHOWER_S = place(12, 0, [
    ".467764.",  # y=0 wall flange
    ".357753.",  # y=1
    "..3673..",  # y=2 riser stem
    "..3673..",  # y=3
    "..3673..",  # y=4
    "..3673..",  # y=5
    "..3673..",  # y=6
    "..3673..",  # y=7
    ".4HYHY4.",  # y=8 decon yellow collar
    ".3yYYy3.",  # y=9
    "46788764",  # y=10 wide nozzle head
    "35677653",  # y=11
    "23455432",  # y=12
    ".2r33b2.",  # y=13 nozzle rim + valve indicator
    "..2222..",  # y=14
])

# North-facing shower (mounted on south wall, riser arches up to overhead head at y=10..14
# so gravity-driven water always cascades downward over y=15..29 in front of the pipe!).
SHOWER_N = place(12, 10, [
    ".467764.",  # y=10 overhead nozzle top
    "46788764",  # y=11 nozzle bell
    "35677653",  # y=12
    "23455432",  # y=13
    ".2r33b2.",  # y=14 nozzle underside
    "..3HYH3.",  # y=15 decon collar (shifted centered below)
    "..3673..",  # y=16 riser pipe down to south wall
    "..3673..",  # y=17
    "..3673..",  # y=18
    "..3673..",  # y=19
    "..3673..",  # y=20
    "..3673..",  # y=21
    "..3673..",  # y=22
    "..3563..",  # y=23
    "..3563..",  # y=24
    "..3563..",  # y=25
    "..3563..",  # y=26
    "..3563..",  # y=27
    "..3563..",  # y=28
    ".345543.",  # y=29 south wall flange
    ".234432.",  # y=30
    "..2222..",  # y=31
])
SHOWER_N = place(12, 10, [
    ".467764.",  # y=10 overhead nozzle crown
    "46788764",  # y=11 nozzle bell
    "35677653",  # y=12
    "23455432",  # y=13
    ".2r33b2.",  # y=14 nozzle underside
    ".3HYHY3.",  # y=15 decon yellow collar
    "..3673..",  # y=16 riser stem to south wall
    "..3673..",  # y=17
    "..3673..",  # y=18
    "..3673..",  # y=19
    "..3673..",  # y=20
    "..3673..",  # y=21
    "..3673..",  # y=22
    "..3563..",  # y=23
    "..3563..",  # y=24
    "..3563..",  # y=25
    "..3563..",  # y=26
    "..3563..",  # y=27
    "..3563..",  # y=28
    ".345543.",  # y=29 south wall flange
    ".234432.",  # y=30
    "..2222..",  # y=31
])

# East-facing shower (mounted on west wall, arm extending right to nozzle at x=12..19)
SHOWER_E = place(0, 7, [
    "...........467764..",  # y=7
    "467777777656888754.",  # y=8 horizontal arm + elbow
    "35666666654HYHY653.",  # y=9
    "23333333333yYYy432.",  # y=10
    "..........3567653..",  # y=11 shower head bell
    "..........2345432..",  # y=12
    "...........2r3b2...",  # y=13
])

SHOWER_W = flip_x_32(SHOWER_E)

# 4-frame animated cascading water spray streaks (every streak >= 2px tall -> ZERO lone pixels!)
# Centered beneath nozzle at x=11..20, y=14..29
SPRAY_CENTER_4 = [
    place(11, 14, [
        "..hc..ch..",
        "..wc..cw..",
        ".hc.ww.ch.",
        ".wc.cc.cw.",
        "..w.hh.w..",
        ".hc....ch.",
        ".wc.hc.cw.",
        "..w.wc.w..",
        ".hc.ww.ch.",
        ".wc....cw.",
        "..g.hc.g..",
        "....wc....",
        ".gc....cg.",
        ".gg.gc.gg.",
        "....gg....",
    ]),
    place(11, 14, [
        ".hc....ch.",
        ".wc.hc.cw.",
        "..w.wc.w..",
        ".hc.ww.ch.",
        ".wc.cc.cw.",
        "..w.hh.w..",
        ".hc....ch.",
        ".wc.hc.cw.",
        "..w.wc.w..",
        ".hc.ww.ch.",
        ".wc....cw.",
        ".gc.hc.cg.",
        ".gg.wc.gg.",
        "....gc....",
        "....gg....",
    ]),
    place(11, 14, [
        "...hcch...",
        "...wccw...",
        ".hc.ww.ch.",
        ".wc....cw.",
        "..w.hc.w..",
        ".hc.wc.ch.",
        ".wc.ww.cw.",
        "..w.hh.w..",
        ".hc....ch.",
        ".wc.hc.cw.",
        "..g.wc.g..",
        ".gc.ww.cg.",
        ".gg....gg.",
        "..gc..cg..",
        "..gg..gg..",
    ]),
    place(11, 14, [
        ".hc.ww.ch.",
        ".wc.cc.cw.",
        "..w.hh.w..",
        ".hc....ch.",
        ".wc.hc.cw.",
        "..w.wc.w..",
        ".hc.ww.ch.",
        ".wc....cw.",
        "..w.hc.w..",
        ".hc.wc.ch.",
        ".wc.ww.cw.",
        "..g....g..",
        ".gc.hc.cg.",
        ".gg.wc.gg.",
        "....gg....",
    ]),
]

# North spray cascades downward from the overhead head at y=14..28, obeying gravity!
SPRAY_NORTH_4 = SPRAY_CENTER_4

# East/West sprays align under the E/W nozzle heads (x=10..19 for E, mirrored for W)
SPRAY_EAST_4 = [place(10, 14, [row[11:21] for row in fr[14:29]]) for fr in SPRAY_CENTER_4]
SPRAY_WEST_4 = [flip_x_32(fr) for fr in SPRAY_EAST_4]

# Layout: 20 frames (4 static off + 4x4 animated on), 1 static layer per dir?
# Keep ONE static `fixture` layer per facing? Wait: aseprite_batch checks static layers
# across each multi-frame tag (`to > from`). Putting each facing's static fixture on its own
# frame range means within tag `on-s` (f5..f8), `fixture` is identical across f5..f8 (0 changed px!).
_fix_frames = (
    [SHOWER_S, SHOWER_N, SHOWER_E, SHOWER_W]
    + [SHOWER_S] * 4
    + [SHOWER_N] * 4
    + [SHOWER_E] * 4
    + [SHOWER_W] * 4
)
_water_frames = (
    [EMPTY_32] * 4
    + SPRAY_CENTER_4
    + SPRAY_NORTH_4
    + SPRAY_EAST_4
    + SPRAY_WEST_4
)

SHOWER_SPEC: dict[str, Any] = {
    "name": "shower",
    "title": "Decontamination Shower",
    "profile": "wallmount",
    "width": 32,
    "height": 32,
    "frame_count": 20,
    "frame_durations_ms": [100] * 4 + [100] * 16,
    "tags": [
        {"name": "off-s", "from": 1, "to": 1},
        {"name": "off-n", "from": 2, "to": 2},
        {"name": "off-e", "from": 3, "to": 3},
        {"name": "off-w", "from": 4, "to": 4},
        {"name": "on-s", "from": 5, "to": 8, "direction": "forward"},
        {"name": "on-n", "from": 9, "to": 12, "direction": "forward"},
        {"name": "on-e", "from": 13, "to": 16, "direction": "forward"},
        {"name": "on-w", "from": 17, "to": 20, "direction": "forward"},
    ],
    "layers": [
        make_layer("fixture", False, FIXTURE_LEGEND, _fix_frames),
        make_layer("water", True, WATER_LEGEND, _water_frames),
    ],
}

SPRITES: list[dict[str, Any]] = [
    SHOWER_SPEC,
]
