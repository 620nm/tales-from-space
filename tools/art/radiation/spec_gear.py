"""Radiation protective gear: radiation suit and hood (item, 4-dir worn, 4-dir held).

Worn frames align symmetrically about x=15.0 (S/N) and canvas-mirrored E/W so zero
mannequin body pixels escape. Zero green glow: leaded yellow-and-rubber PPE only.
"""
from __future__ import annotations

from pathlib import Path
import sys
from typing import Any

_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

from common import P, flip_x_32, make_layer, place, sym15  # noqa: E402

SUIT_LEGEND = {
    "o": P["EY1"],  # dark yellow-olive outline
    "y": P["EY2"],  # yellow shadow
    "Y": P["EY3"],  # yellow mid
    "H": P["EY4"],  # yellow highlight
    "L": P["EY5"],  # yellow specular
    "k": P["RB1"],  # dark rubber outline/boots/gloves
    "r": P["RB2"],  # rubber shadow
    "R": P["RB3"],  # rubber highlight
    "s": P["S4"],   # steel clasp mid
    "S": P["S6"],   # steel clasp highlight
    "d": P["M2"],   # lead seam dark
    "g": P["G1"],   # lead glass visor dark
    "G": P["G2"],   # lead glass visor mid
    "V": P["G3"],   # lead glass visor highlight
}

# ==============================================================================
# 4a. Radiation Suit (rad_suit.aseprite) — wearable profile, 13 frames
#     Tags: item(f1), worn-{s,n,e,w}(f2..f5), held_l-{s,n,e,w}(f6..f9), held_r-{s,n,e,w}(f10..f13)
# ==============================================================================

# Folded 3/4 world item (~20x16 at x=6..25, y=9..24) — compact folded garment, NOT standing doll.
SUIT_ITEM = place(6, 9, [
    "....oooooooooooo....",
    "..ooHHLLLLLLLLHHoo..",
    ".oHHLLHHHHHHHHLLHHo.",
    ".oHYYHddddddddHYYHo.",
    "oHYYHdYYYYYYYYdHYYHo",
    "oHYYHdYHHssHHYdHYYHo",
    "oHYYHdYHYSSYHYdHYYHo",
    "oYyyHdYYYYYYYYdHyyYo",
    "oYyyoddddddddddoYyYo",
    "okkkoyyyyyyyyyyokkko",
    "okrkoyyYYYYYYyyokrko",
    ".okkoyyyyyyyyyyokko.",
    "..ooyykkkkkkkkyyoo..",
    "..ookkrrrrrRRrkkoo..",
    "...okkkkkkkkkkkko...",
    "....kkkkkkkkkkkk....",
])

# Worn SOUTH (symmetric about x=15.0; covers mannequin torso/arms/legs y=10..31;
# preserves armpit notches (10,16..17)/(20,16..17) and leg gap x=15, y=24..31).
SUIT_WORN_S = sym15([
    "...........oo...",  # y=10 (collar shoulders x=11..12 + mirror 18..19; neck gap inside)
    "..........oHHLLH",  # y=11 (x=10..15 -> 10..20)
    ".........oHLLHHH",  # y=12 (x=9..15 -> 9..21)
    "........oHHYYHdd",  # y=13 (x=8..15 -> 8..22)
    "........oHYYYHdS",  # y=14 (zipper & chest clasp)
    ".......oHHYYYHdY",  # y=15 (x=7..15 -> 7..23)
    ".......oHY.oYHdY",  # y=16 (armpit notch at x=10 & x=20!)
    ".......oYy.oYHdY",  # y=17 (armpit notch at x=10 & x=20!)
    ".......oYykoYHdS",  # y=18 (arms touch torso, belt buckle)
    ".......okRkoYYdY",  # y=19 (gloved wrists + waist)
    ".......okrkdkkdk",  # y=20 (heavy rubber belt across waist)
    "........kk.orrRr",  # y=21 (gloves x=8..9, belt buckle x=11..19)
    "..........oHYYYY",  # y=22 (hips x=10..20)
    "..........oYYYYd",  # y=23 (crotch seam)
    "..........oHYYo.",  # y=24 (legs x=10..14 & 16..20, leg gap x=15!)
    "..........oYYYo.",  # y=25
    "..........oYYyo.",  # y=26
    "...........oYyo.",  # y=27 (knees x=11..14 & 16..19)
    "...........oYyo.",  # y=28
    "..........okRko.",  # y=29 (boot cuffs x=10..14 & 16..20)
    ".........okrrko.",  # y=30 (heavy leaded boots x=9..14 & 16..21)
    ".........okkkko.",  # y=31 (boot soles)
], y0=10)

# Adjust y=10 collar so mannequin (10, x=11..19) is 100% covered!
SUIT_WORN_S = sym15([
    "...........oHHLL",  # y=10 (x=11..19 fully covered!)
    "..........oHHLLH",  # y=11
    ".........oHLLHHH",  # y=12
    "........oHHYYHdd",  # y=13
    "........oHYYYHdS",  # y=14
    ".......oHHYYYHdY",  # y=15
    ".......oHY.oYHdY",  # y=16 (armpit notch x=10, 20)
    ".......oYy.oYHdY",  # y=17 (armpit notch x=10, 20)
    ".......oYykoYHdS",  # y=18
    ".......okRkoYYdY",  # y=19
    ".......okrkdkkdk",  # y=20
    "........kk.orrRr",  # y=21
    "..........oHYYYY",  # y=22
    "..........oYYYYd",  # y=23
    "..........oHYYo.",  # y=24 (leg gap x=15)
    "..........oYYYo.",  # y=25
    "..........oYYyo.",  # y=26
    "...........oYyo.",  # y=27
    "...........oYyo.",  # y=28
    "..........okRko.",  # y=29
    ".........okrrko.",  # y=30
    ".........okkkko.",  # y=31
], y0=10)

# Worn NORTH (back view, symmetric about x=15.0: reinforced back seam & harness).
SUIT_WORN_N = sym15([
    "...........oHHLL",  # y=10
    "..........oHHLLH",  # y=11
    ".........oHLLHHY",  # y=12
    "........oHHYddHY",  # y=13 (shoulder harness straps)
    "........oHYYddYY",  # y=14
    ".......oHHYYddYY",  # y=15
    ".......oHY.oYYdY",  # y=16 (armpit notch x=10, 20)
    ".......oYy.oYYdY",  # y=17 (armpit notch x=10, 20)
    ".......oYykoYYdY",  # y=18
    ".......okRkoYYdY",  # y=19
    ".......okrkdkkkk",  # y=20 (belt back)
    "........kk.orrrr",  # y=21
    "..........oHYYYY",  # y=22
    "..........oYYYYy",  # y=23
    "..........oHYYo.",  # y=24
    "..........oYYYo.",  # y=25
    "..........oYYyo.",  # y=26
    "...........oYyo.",  # y=27
    "...........oYyo.",  # y=28
    "..........okRko.",  # y=29
    ".........okrrko.",  # y=30
    ".........okkkko.",  # y=31
], y0=10)

# Worn EAST (side profile facing right, covers mannequin E y=10..31).
# Mannequin E spans: y10:13..18, y11:12..18, y12:11..18, y13-17:11..19,
# y18-20:12..20, y21:12..18, y22:13..18, y23-28:13..17, y29:13..18, y30-31:13..19
SUIT_WORN_E = place(11, 10, [
    "..oHLLHo..",  # y=10 (x=13..18)
    ".oHLLHHHo.",  # y=11 (x=12..19)
    "oHLLHHHHYo",  # y=12 (x=11..20)
    "oHYdHHYYYo",  # y=13 (x=11..20)
    "oHYdHYYYYo",  # y=14
    "oHYdHYYYYo",  # y=15
    "oYYdHYYYYo",  # y=16
    "oYYdHYYYYo",  # y=17
    ".oYdkRYYYo",  # y=18 (x=12..20)
    ".oYdkrYYYo",  # y=19 (x=12..20)
    ".okkkrrkko",  # y=20 (x=12..20 belt + glove)
    ".orrrrrko.",  # y=21 (x=12..19)
    "..oHYYYYo.",  # y=22 (x=13..19)
    "..oHYYyo..",  # y=23 (x=13..18)
    "..oYYYyo..",  # y=24
    "..oYYYyo..",  # y=25
    "..oYYyyo..",  # y=26
    "..oYYyyo..",  # y=27
    "..oyyyyo..",  # y=28
    "..okRRko..",  # y=29 (x=13..18)
    "..okrrrko.",  # y=30 (x=13..19)
    "..okkkkko.",  # y=31 (x=13..19)
])

SUIT_WORN_W = flip_x_32(SUIT_WORN_E)

# Held folded radiation suit bundles positioned around first_party.ron grip coordinates
_HELD_SUIT_BUNDLE = [
    ".oooooo.",
    "oHHLLHHo",
    "oHYYYYHo",
    "oYddddYo",
    "okrrrrko",
    ".kkkkkk.",
]
SUIT_HELD_LS = place(18, 17, _HELD_SUIT_BUNDLE)
SUIT_HELD_LN = place(5, 17, _HELD_SUIT_BUNDLE)
SUIT_HELD_LE = place(16, 17, _HELD_SUIT_BUNDLE)
SUIT_HELD_LW = place(13, 17, _HELD_SUIT_BUNDLE)

SUIT_HELD_RS = place(5, 17, _HELD_SUIT_BUNDLE)
SUIT_HELD_RN = place(18, 17, _HELD_SUIT_BUNDLE)
SUIT_HELD_RE = place(9, 17, _HELD_SUIT_BUNDLE)
SUIT_HELD_RW = place(7, 17, _HELD_SUIT_BUNDLE)

RAD_SUIT_SPEC: dict[str, Any] = {
    "name": "rad_suit",
    "title": "Radiation Suit",
    "profile": "wearable",
    "width": 32,
    "height": 32,
    "frame_count": 13,
    "frame_durations_ms": [100] * 13,
    "tags": [
        {"name": "item", "from": 1, "to": 1},
        {"name": "worn-s", "from": 2, "to": 2},
        {"name": "worn-n", "from": 3, "to": 3},
        {"name": "worn-e", "from": 4, "to": 4},
        {"name": "worn-w", "from": 5, "to": 5},
        {"name": "held_l-s", "from": 6, "to": 6},
        {"name": "held_l-n", "from": 7, "to": 7},
        {"name": "held_l-e", "from": 8, "to": 8},
        {"name": "held_l-w", "from": 9, "to": 9},
        {"name": "held_r-s", "from": 10, "to": 10},
        {"name": "held_r-n", "from": 11, "to": 11},
        {"name": "held_r-e", "from": 12, "to": 12},
        {"name": "held_r-w", "from": 13, "to": 13},
    ],
    "layers": [
        make_layer(
            "suit",
            True,
            SUIT_LEGEND,
            [
                SUIT_ITEM,
                SUIT_WORN_S, SUIT_WORN_N, SUIT_WORN_E, SUIT_WORN_W,
                SUIT_HELD_LS, SUIT_HELD_LN, SUIT_HELD_LE, SUIT_HELD_LW,
                SUIT_HELD_RS, SUIT_HELD_RN, SUIT_HELD_RE, SUIT_HELD_RW,
            ],
        ),
    ],
}

# ==============================================================================
# 4b. Radiation Hood (rad_hood.aseprite) — wearable profile, 13 frames
#     Tags: item(f1), worn-{s,n,e,w}(f2..f5), held_l-{s,n,e,w}(f6..f9), held_r-{s,n,e,w}(f10..f13)
# ==============================================================================

# World item hood (~14x14 at x=9..22, y=10..23)
HOOD_ITEM = place(9, 10, [
    "...oooooooo...",
    "..oHHLLLLHHo..",
    ".oHLLHHHHLLHo.",
    ".oHYYkkkkYYHo.",
    "oHYYkVGGGkYYHo",
    "oHYYkVGGgkYYHo",
    "oHYYkGGggkYYHo",
    "oYYykggggkyYYo",
    "oYYykrrrrkyYYo",
    ".oYykRssRkyYo.",
    ".oyykkkkkkyyo.",
    "..oyyyyyyyyo..",
    "...oooooooo...",
    "..............",
])

# Worn SOUTH (symmetric about x=15.0; covers mannequin S head y=3..9 fully:
# y3:14..16, y4:13..17, y5:12..18, y6:11..19, y7:11..19, y8:12..18, y9:13..17)
HOOD_WORN_S = sym15([
    ".............ooo",  # y=2 (hood crown x=13..17)
    "............oHLL",  # y=3 (x=12..18)
    "...........oHLLH",  # y=4 (x=11..19)
    "..........oHYYkk",  # y=5 (x=10..20 visor top)
    "..........oHYkVG",  # y=6 (x=10..20 lead glass visor)
    "..........oHYkGg",  # y=7 (x=10..20 lead glass visor)
    "..........oYykgg",  # y=8 (x=10..20)
    "...........oykRr",  # y=9 (respirator filter & collar)
    "............okkk",  # y=10 (neck seal)
], y0=2)

# Worn NORTH (back of hood, symmetric about x=15.0)
HOOD_WORN_N = sym15([
    ".............ooo",  # y=2
    "............oHLL",  # y=3
    "...........oHLLH",  # y=4
    "..........oHYYHY",  # y=5
    "..........oHYYdY",  # y=6 (rear seam)
    "..........oYYYdY",  # y=7
    "..........oYyydu",  # placeholder replaced below
    "...........oyyyd",  # y=9
    "............oooo",  # y=10
], y0=2)
# Fix typo 'u' -> 'y' cleanly:
HOOD_WORN_N = sym15([
    ".............ooo",  # y=2
    "............oHLL",  # y=3
    "...........oHLLH",  # y=4
    "..........oHYYHY",  # y=5
    "..........oHYYdY",  # y=6
    "..........oYYYdY",  # y=7
    "..........oYyydy",  # y=8
    "...........oyyyd",  # y=9
    "............oooo",  # y=10
], y0=2)

# Worn EAST (covers mannequin E head y=3..9:
# y3:14..17, y4:13..18, y5-6:12..19, y7:12..20, y8:12..19, y9:13..19)
HOOD_WORN_E = place(11, 2, [
    "..oooooo..",  # y=2 (x=13..18)
    ".oHLLLLHo.",  # y=3 (x=12..19)
    "oHLLHHHHYo",  # y=4 (x=11..20)
    "oHYYHHkkko",  # y=5 (x=11..20)
    "oHYYHkVGGk",  # y=6 (x=11..20 visor faces right)
    "oHYYHkGGgk",  # y=7 (x=11..20)
    "oYYyHkgggk",  # y=8 (x=11..20)
    ".oyyykRrk.",  # y=9 (x=12..19 respirator)
    "..ooykkko.",  # y=10 (x=13..19 collar)
])

HOOD_WORN_W = flip_x_32(HOOD_WORN_E)

_HELD_HOOD = [
    ".ooooo.",
    "oHLLLHo",
    "oHkVGko",
    "oYkggko",
    ".okrrk.",
    "..ooo..",
]
HOOD_HELD_LS = place(19, 17, _HELD_HOOD)
HOOD_HELD_LN = place(5, 17, _HELD_HOOD)
HOOD_HELD_LE = place(17, 17, _HELD_HOOD)
HOOD_HELD_LW = place(14, 17, _HELD_HOOD)

HOOD_HELD_RS = place(5, 17, _HELD_HOOD)
HOOD_HELD_RN = place(19, 17, _HELD_HOOD)
HOOD_HELD_RE = place(10, 17, _HELD_HOOD)
HOOD_HELD_RW = place(8, 17, _HELD_HOOD)

RAD_HOOD_SPEC: dict[str, Any] = {
    "name": "rad_hood",
    "title": "Radiation Hood",
    "profile": "wearable",
    "width": 32,
    "height": 32,
    "frame_count": 13,
    "frame_durations_ms": [100] * 13,
    "tags": [
        {"name": "item", "from": 1, "to": 1},
        {"name": "worn-s", "from": 2, "to": 2},
        {"name": "worn-n", "from": 3, "to": 3},
        {"name": "worn-e", "from": 4, "to": 4},
        {"name": "worn-w", "from": 5, "to": 5},
        {"name": "held_l-s", "from": 6, "to": 6},
        {"name": "held_l-n", "from": 7, "to": 7},
        {"name": "held_l-e", "from": 8, "to": 8},
        {"name": "held_l-w", "from": 9, "to": 9},
        {"name": "held_r-s", "from": 10, "to": 10},
        {"name": "held_r-n", "from": 11, "to": 11},
        {"name": "held_r-e", "from": 12, "to": 12},
        {"name": "held_r-w", "from": 13, "to": 13},
    ],
    "layers": [
        make_layer(
            "hood",
            True,
            SUIT_LEGEND,
            [
                HOOD_ITEM,
                HOOD_WORN_S, HOOD_WORN_N, HOOD_WORN_E, HOOD_WORN_W,
                HOOD_HELD_LS, HOOD_HELD_LN, HOOD_HELD_LE, HOOD_HELD_LW,
                HOOD_HELD_RS, HOOD_HELD_RN, HOOD_HELD_RE, HOOD_HELD_RW,
            ],
        ),
    ],
}


def verify_mannequin_coverage() -> list[str]:
    """Assert worn suit (y>=10) and hood (y<=9) cover 100% of human mannequin pixels."""
    from dmi_refs import load_human_mannequin
    man = load_human_mannequin()
    errs: list[str] = []
    suits = {"s": SUIT_WORN_S, "n": SUIT_WORN_N, "e": SUIT_WORN_E, "w": SUIT_WORN_W}
    hoods = {"s": HOOD_WORN_S, "n": HOOD_WORN_N, "e": HOOD_WORN_E, "w": HOOD_WORN_W}
    for d in ("s", "n", "e", "w"):
        for y in range(32):
            for x in range(32):
                if man[d][y][x] != ".":
                    if y <= 9 and hoods[d][y][x] == ".":
                        errs.append(f"rad_hood {d}: uncovered head pixel ({x},{y})")
                    if y >= 10 and suits[d][y][x] == ".":
                        errs.append(f"rad_suit {d}: uncovered body pixel ({x},{y})")
    return errs


SPRITES: list[dict[str, Any]] = [
    RAD_SUIT_SPEC,
    RAD_HOOD_SPEC,
]
