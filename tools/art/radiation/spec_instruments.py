"""Radiation detection instruments: Geiger counter, dose badge, wall radiation alarm."""
from __future__ import annotations

from pathlib import Path
import sys
from typing import Any

_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

from common import EMPTY_32, P, make_layer, place  # noqa: E402

# ==============================================================================
# 1. Geiger Counter (geiger_counter.aseprite) — 3/4-fixture
#    Ref: tg icons/obj/devices/scanner.dmi (geiger_off, geiger_on_1..5)
#    Tags: off(f1), idle(f2), low(f3), med(f4), high(f5), extreme(f6..f7)
#    Also held_l-{s,n,e,w} (f8..f11) and held_r-{s,n,e,w} (f12..f15)
# ==============================================================================
GEIGER_HOUSING_LEGEND = {
    "o": P["M1"],   # machine-1-outline
    "d": P["M2"],   # machine-2-shadow
    "m": P["M4"],   # machine-4-mid
    "s": P["M6"],   # machine-6-highlight
    "h": P["S7"],   # structure-7-highlight
    "k": P["RB1"],  # dark rubber grip
    "r": P["RB2"],  # rubber mid
    "b": P["EY1"],  # eng yellow outline/dark
    "y": P["EY2"],  # eng yellow shadow
    "Y": P["EY3"],  # eng yellow mid
    "H": P["EY4"],  # eng yellow bright
    "L": P["EY5"],  # eng yellow specular
}

GEIGER_METER_LEGEND = {
    "0": P["M2"],     # dark unlit screen
    "1": P["M3"],     # muted bezel/dead LED
    "g": P["SG3"],    # green safe fill
    "G": P["SIG_G"],  # green active signal
    "c": P["EY3"],    # low amber fill
    "C": P["SIG_C"],  # caution signal yellow
    "p": P["EO1"],    # med orange dark
    "O": P["EO2"],    # med orange bright
    "P": P["EO3"],    # med orange highlight
    "f": P["FR2"],    # high red dark
    "R": P["FR4"],    # high red bright
    "F": P["SIG_F"],  # extreme fault red-orange
    "w": P["NW"],     # needle / dial tick
}

# 14x22 handheld Geiger counter centered at (9, 5)
# Top bevel bright (L/H), lower grip/base properly shaded (y/b/k) for crisp top-down luma.
GEIGER_BODY = place(9, 5, [
    "..oooooooooo..",
    ".oLLLLLLLLLLo.",
    ".oLHHHHHHHHLo.",
    ".oHddddddddHo.",
    ".oHd......dHo.",
    ".oHd......dHo.",
    ".oHd......dHo.",
    ".oHd......dHo.",
    ".oHddddddddHo.",
    "okHYYYYYYYYHko",
    "orHhhssssHHhro",
    "okYYYYYYYYYYko",
    "orYYddmmddYYro",
    "okYYmmddmmYYko",
    "orYyddmmddyYro",
    ".oyyyYYYYyyyo.",
    ".oyyyY..Yyyyo.",
    ".oyyyY..Yyyyo.",
    ".oyyyyyyyyyyo.",
    ".obbbbyybbbbo.",
    ".okkkkkkkkkko.",
    "..oooooooooo..",
])

def _geiger_meter(screen_rows: list[str], led: str) -> list[str]:
    """Place the 6x4 meter display at (13, 9) and 2x2 status LED at (15, 21)."""
    canvas = [["."] * 32 for _ in range(32)]
    for dy, row in enumerate(screen_rows):
        for dx, ch in enumerate(row):
            if ch != ".":
                canvas[9 + dy][13 + dx] = ch
    for dy in range(2):
        for dx in range(2):
            canvas[21 + dy][15 + dx] = led
    return ["".join(r) for r in canvas]

GEIGER_M_OFF = _geiger_meter([
    "000000",
    "011110",
    "000000",
    "000000",
], "1")

GEIGER_M_IDLE = _geiger_meter([
    "gGGGGg",
    "GGwGGG",
    "gGwgGg",
    "gggggg",
], "G")

GEIGER_M_LOW = _geiger_meter([
    "cCCCCc",
    "CCCwCC",
    "ccCwcc",
    "cccccc",
], "C")

GEIGER_M_MED = _geiger_meter([
    "OPPPPO",
    "OOOwOO",
    "ppOwpp",
    "pppppp",
], "O")

GEIGER_M_HIGH = _geiger_meter([
    "RRRRRR",
    "RRFFwR",
    "ffRRwf",
    "ffffff",
], "R")

GEIGER_M_EXT1 = _geiger_meter([
    "FFFFFF",
    "FFCCwF",
    "RRFFwR",
    "RRRRRR",
], "F")

GEIGER_M_EXT2 = _geiger_meter([
    "FFCCFF",
    "CCFFwC",
    "FFRRwF",
    "ffRRff",
], "C")

# Compact held Geiger counter positioned at first_party.ron grip points:
# held_l: s=(22,20), n=(8,20), e=(20,20), w=(17,20)
# held_r: s=(8,20),  n=(22,20), e=(13,20), w=(11,20)
_HELD_GEIGER_V = [
    ".oooo.",
    "oHHHHo",
    "oHddHo",
    "oYYYYo",
    "oYYYYo",
    "oyyyyo",
    ".oooo.",
]
_HELD_GEIGER_H = [
    ".ooooo.",
    "oHHHddo",
    "oYYYYYo",
    "oyyyyyo",
    ".ooooo.",
]

GEIGER_HELD_LS = place(19, 17, _HELD_GEIGER_V)
GEIGER_HELD_LN = place(6, 17, _HELD_GEIGER_V)
GEIGER_HELD_LE = place(17, 18, _HELD_GEIGER_H)
GEIGER_HELD_LW = place(14, 18, _HELD_GEIGER_H)

GEIGER_HELD_RS = place(6, 17, _HELD_GEIGER_V)
GEIGER_HELD_RN = place(19, 17, _HELD_GEIGER_V)
GEIGER_HELD_RE = place(10, 18, _HELD_GEIGER_H)
GEIGER_HELD_RW = place(8, 18, _HELD_GEIGER_H)

GEIGER_SPEC: dict[str, Any] = {
    "name": "geiger_counter",
    "title": "Geiger Counter",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 15,
    "frame_durations_ms": [100, 100, 100, 100, 100, 200, 200] + [100] * 8,
    "tags": [
        {"name": "off", "from": 1, "to": 1},
        {"name": "idle", "from": 2, "to": 2},
        {"name": "low", "from": 3, "to": 3},
        {"name": "med", "from": 4, "to": 4},
        {"name": "high", "from": 5, "to": 5},
        {"name": "extreme", "from": 6, "to": 7, "direction": "forward"},
        {"name": "held_l-s", "from": 8, "to": 8},
        {"name": "held_l-n", "from": 9, "to": 9},
        {"name": "held_l-e", "from": 10, "to": 10},
        {"name": "held_l-w", "from": 11, "to": 11},
        {"name": "held_r-s", "from": 12, "to": 12},
        {"name": "held_r-n", "from": 13, "to": 13},
        {"name": "held_r-e", "from": 14, "to": 14},
        {"name": "held_r-w", "from": 15, "to": 15},
    ],
    "layers": [
        make_layer(
            "housing",
            False,
            GEIGER_HOUSING_LEGEND,
            [GEIGER_BODY] * 7 + [EMPTY_32] * 8,
        ),
        make_layer(
            "meter",
            True,
            GEIGER_METER_LEGEND,
            [
                GEIGER_M_OFF,
                GEIGER_M_IDLE,
                GEIGER_M_LOW,
                GEIGER_M_MED,
                GEIGER_M_HIGH,
                GEIGER_M_EXT1,
                GEIGER_M_EXT2,
            ] + [EMPTY_32] * 8,
        ),
        make_layer(
            "held",
            False,
            GEIGER_HOUSING_LEGEND,
            [EMPTY_32] * 7 + [
                GEIGER_HELD_LS, GEIGER_HELD_LN, GEIGER_HELD_LE, GEIGER_HELD_LW,
                GEIGER_HELD_RS, GEIGER_HELD_RN, GEIGER_HELD_RE, GEIGER_HELD_RW,
            ],
        ),
    ],
}

# ==============================================================================
# 2. Dose Badge (dose_badge.aseprite) — 3/4-fixture
#    Clip-on film/TLD radiation dosimeter badge.
#    Tags: idle(f1) clean white-blue film, warn(f2) amber exposed, exposed(f3) red/dark
# ==============================================================================
BADGE_BODY_LEGEND = {
    "o": P["M1"],
    "s": P["S4"],
    "m": P["S6"],
    "h": P["S8"],
    "w": P["MW3"],
    "l": P["MW2"],
    "g": P["MW1"],
    "y": P["EY3"],
    "Y": P["EY4"],
    "b": P["EY2"],
    "d": P["M3"],
}

BADGE_FILM_LEGEND = {
    "c": P["MB4"],   # clean dosimeter film
    "C": P["MB5"],   # clean highlight
    "a": P["EY3"],   # amber dose shift
    "A": P["EY4"],   # amber highlight
    "r": P["FR2"],   # heavy exposure dark crimson
    "R": P["FR3"],   # heavy exposure red
}

# 14x18 clip-on badge centered at (9, 7)
BADGE_BODY = place(9, 7, [
    ".....oooo.....",
    "....ohmmho....",
    "....osmmso....",
    ".oooossssoooo.",
    "owwwwwwwwwwwwo",
    "owYYYYYYYYYYwo",
    "owyyyyyyyyyywo",
    "owlllddddlllwo",
    "owll......llwo",
    "owll......llwo",
    "owll......llwo",
    "owll......llwo",
    "owggddddddggwo",
    "owggbbbbbbggwo",
    "owggggggggggwo",
    "oggggggggggggo",
    ".oooooooooooo.",
    "..............",
])

BADGE_FILM_IDLE = place(13, 15, [
    "CCCCCC",
    "CccccC",
    "cccccc",
    "cccccc",
])

BADGE_FILM_WARN = place(13, 15, [
    "AAAAAA",
    "AaaaaA",
    "aaaaaa",
    "aaaaaa",
])

BADGE_FILM_EXPOSED = place(13, 15, [
    "RRRRRR",
    "RrrrrR",
    "rrrrrr",
    "rrrrrr",
])

DOSE_BADGE_SPEC: dict[str, Any] = {
    "name": "dose_badge",
    "title": "Dose Badge",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 3,
    "frame_durations_ms": [100, 100, 100],
    "tags": [
        {"name": "idle", "from": 1, "to": 1},
        {"name": "warn", "from": 2, "to": 2},
        {"name": "exposed", "from": 3, "to": 3},
    ],
    "layers": [
        make_layer("casing", False, BADGE_BODY_LEGEND, [BADGE_BODY] * 3),
        make_layer("film", True, BADGE_FILM_LEGEND, [BADGE_FILM_IDLE, BADGE_FILM_WARN, BADGE_FILM_EXPOSED]),
    ],
}

# ==============================================================================
# 3. Wall Radiation Alarm (radiation_alarm.aseprite) — wallmount profile!
#    CRITICAL: NO hard dark outer outline (`BLK`, `INK`, `SD1..2`, `*-1-outline`)
#    on the outer perimeter! Uses step 2/3 bevels so it sits flush on walls.
#    Tags: off-s(f1), normal-s(f2), warning-s(f3..f4), hazard-s(f5..f6)
#    (`-s` suffix matches `Faces(27, Sprite/Anim(..., s))` in 95-originals.ron)
# ==============================================================================
ALARM_HOUSING_LEGEND = {
    # Outer bevels: strictly step 2+ (NO *-1-outline, BLK, INK, SD1..2)
    "2": P["S2"],   # bottom/lower bevel shadow
    "3": P["S3"],   # side bevel mid-dark
    "4": P["S4"],   # housing mid-shadow
    "5": P["S5"],   # housing mid
    "6": P["S6"],   # housing light
    "7": P["S7"],   # top highlight bevel
    "y": P["EY2"],  # hazard stripe shadow (step 2, safe)
    "Y": P["EY3"],  # hazard stripe mid
    "H": P["EY4"],  # hazard stripe bright
    # Interior recessed pixels only (strictly inside outer ring)
    "d": P["M2"],   # interior recess dark
    "m": P["M3"],   # interior bezel mid
    "k": P["M1"],   # interior trefoil ink (strictly non-perimeter!)
}

ALARM_INDICATORS_LEGEND = {
    "0": P["M2"],     # dark unlit screen/lamp
    "1": P["M3"],     # muted unpowered bar
    "g": P["SG3"],    # normal green
    "G": P["SIG_G"],  # normal bright green LED
    "c": P["EY3"],    # warning yellow
    "C": P["SIG_C"],  # warning bright yellow LED
    "o": P["EO2"],    # warning amber alt
    "r": P["FR3"],    # hazard red
    "R": P["FR4"],    # hazard bright red
    "F": P["SIG_F"],  # hazard fault emissive red-orange
}

# 20x16 flush wall-mounted box at (6, 8)
# Outer ring uses ONLY {2,3,4,5,6,7,y,Y,H} — zero hard dark outer outlines!
# Left badge displays crisp 3-lobe radiation trefoil (2 upper lobes, hub, 1 lower lobe).
ALARM_HOUSING = place(6, 8, [
    ".677777777777777776.",
    "57HHHHHHHHHHHHHHHH75",
    "56YYYYYYYYYYYYYYYY65",
    "46666666666666666664",
    "46HHHHHHH6dddddd6654",
    "46HkkHkkH6d....d6..4",
    "46HkkHkkH6d....d6..4",
    "46HHkkkHH6d....d6554",
    "46YYHkkHY6d....d6554",
    "45YYkkkkY6dddddd6554",
    "45555555555555555554",
    "3444mmmmmmmmmmmm4443",
    "3444dddddddddddd4443",
    "33333333333333333333",
    "22222222222222222222",
    ".222222222222222222.",
])

def _alarm_ind(screen_rows: list[str], led: str) -> list[str]:
    """Place 4x4 telemetry display at (17, 13) and 2x2 status beacon at (23, 13)."""
    canvas = [["."] * 32 for _ in range(32)]
    for dy, row in enumerate(screen_rows):
        for dx, ch in enumerate(row):
            if ch != ".":
                canvas[13 + dy][17 + dx] = ch
    for dy in range(2):
        for dx in range(2):
            canvas[13 + dy][23 + dx] = led
    return ["".join(r) for r in canvas]

ALARM_IND_OFF = _alarm_ind([
    "0000",
    "0110",
    "0110",
    "0000",
], "1")

ALARM_IND_NORMAL = _alarm_ind([
    "gggg",
    "gGGg",
    "gGGg",
    "gggg",
], "G")

ALARM_IND_WARN1 = _alarm_ind([
    "CCCC",
    "CccC",
    "cccc",
    "oooo",
], "C")

ALARM_IND_WARN2 = _alarm_ind([
    "oooo",
    "oCCo",
    "CCCC",
    "cccc",
], "o")

ALARM_IND_HAZ1 = _alarm_ind([
    "FFFF",
    "FRRF",
    "RRRR",
    "rrrr",
], "F")

ALARM_IND_HAZ2 = _alarm_ind([
    "rrrr",
    "rFFr",
    "FFRR",
    "RRRR",
], "r")

RADIATION_ALARM_SPEC: dict[str, Any] = {
    "name": "radiation_alarm",
    "title": "Wall Radiation Alarm",
    "profile": "wallmount",
    "width": 32,
    "height": 32,
    "frame_count": 6,
    "frame_durations_ms": [100, 100, 200, 200, 200, 200],
    "tags": [
        {"name": "off-s", "from": 1, "to": 1},
        {"name": "normal-s", "from": 2, "to": 2},
        {"name": "warning-s", "from": 3, "to": 4, "direction": "forward"},
        {"name": "hazard-s", "from": 5, "to": 6, "direction": "forward"},
    ],
    "layers": [
        make_layer("housing", False, ALARM_HOUSING_LEGEND, [ALARM_HOUSING] * 6),
        make_layer(
            "indicators",
            True,
            ALARM_INDICATORS_LEGEND,
            [
                ALARM_IND_OFF,
                ALARM_IND_NORMAL,
                ALARM_IND_WARN1,
                ALARM_IND_WARN2,
                ALARM_IND_HAZ1,
                ALARM_IND_HAZ2,
            ],
        ),
    ],
}

SPRITES: list[dict[str, Any]] = [
    GEIGER_SPEC,
    DOSE_BADGE_SPEC,
    RADIATION_ALARM_SPEC,
]
