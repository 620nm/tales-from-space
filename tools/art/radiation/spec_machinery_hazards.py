"""Radiation machinery & hazard objects: waste barrel, radiation collector, RTG, rad grenade, hidden emitter."""
from __future__ import annotations

from pathlib import Path
import sys
from typing import Any

_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

from common import P, make_layer, place  # noqa: E402

# ==============================================================================
# 10. Radioactive Waste Barrel (waste_barrel.aseprite) — 3/4-fixture, 2 frames
#     55-gallon ribbed industrial yellow hazard drum: intact(f1), broken(f2) with leaking sludge.
# ==============================================================================
BARREL_LEGEND = {
    "o": P["M1"],
    "d": P["M2"],
    "m": P["M4"],
    "s": P["S5"],
    "S": P["S6"],
    "H": P["S7"],
    "k": P["RB1"],
    "b": P["EY1"],
    "y": P["EY2"],
    "Y": P["EY3"],
    "E": P["EY4"],
    "L": P["EY5"],
    "g": P["SG2"],  # murky radioactive sludge shadow
    "G": P["SG3"],  # sludge mid
    "l": P["SG4"],  # sludge highlight
}

# Intact upright 18x24 ribbed industrial yellow hazard drum at (7, 4)
BARREL_INTACT = place(7, 4, [
    "....oooooooooo....",
    "..ooHHSSSSSSHHoo..",
    ".oHSSmmmmmmmmSSHoo",
    "oHSmmSSmmmmmmmdSHo",
    "oHSSmmmmmmmmmmdSHo",
    "oHooSSmmmmmmSSooHo",
    "oHoEELLLLLLLLEEoo.",
    "oHLEEEEEEEEEEEELHo",
    "ooSSmmmmmmmmmmSSoo",
    "oHLEEYYYYYYYYEELHo",
    "oHLEYYkkYYkkYYELHo",
    "oHLEYYkkYYkkYYELHo",
    "oHLEYYYYkkYYYYELHo",
    "oHLEYYYkkkkYYYELHo",
    "oHLEYYYYYYYYYYELHo",
    "ooSSmmmmmmmmmmSSoo",
    "oHLYYYYYYYYYYYYLHo",
    "oHLYYYYYYYYYYYYLHo",
    "oHLYyyyyyyyyyyYLHo",
    "oHlyyyyyyyyyyyylHo",
    "oHbbbbbbbbbbbbbbHo",
    ".odmmmmmmmmmmmmmdo",
    "..oodddddddddddoo.",
    "....ooooooooooo...",
])
# Fix clean symmetry on row 2, 6, 19:
BARREL_INTACT = place(7, 4, [
    "....oooooooooo....",
    "..ooHHSSSSSSHHoo..",
    ".oHSSmmmmmmmmSSHo.",
    "oHSmmSSmmmmmmmdSHo",
    "oHSSmmmmmmmmmmdSHo",
    "oHooSSmmmmmmSSooHo",
    "oHLEELLLLLLLLEELHo",
    "oHLEEEEEEEEEEEELHo",
    "ooSSmmmmmmmmmmSSoo",
    "oHLEEYYYYYYYYEELHo",
    "oHLEYYkkYYkkYYELHo",
    "oHLEYYkkYYkkYYELHo",
    "oHLEYYYYkkYYYYELHo",
    "oHLEYYYkkkkYYYELHo",
    "oHLEYYYYYYYYYYELHo",
    "ooSSmmmmmmmmmmSSoo",
    "oHLYYYYYYYYYYYYLHo",
    "oHLYYYYYYYYYYYYLHo",
    "oHLYyyyyyyyyyyYLHo",
    "oHbyyyyyyyyyyyybHo",
    "oHbbbbbbbbbbbbbbHo",
    ".odmmmmmmmmmmmmmdo",
    "..oodddddddddddoo.",
    "....oooooooooo....",
])

# Broken/ruptured barrel with torn side gash & connected murky sludge leak at base (pieces == 1!)
BARREL_BROKEN = place(5, 5, [
    "......oooooooooo......",
    "....ooHHSSSSSSHHoo....",
    "...oHSSmmmmmmmmSSHo...",
    "..oHSmmSSmmmmmmmdSHo..",
    "..oHSSmmmmmmmmmmdSHo..",
    "..oHooSSmmmmmmSSooHo..",
    "..oHLEELLLLLLLLEELHo..",
    "..oHLEEEEEEEEEEEELHo..",
    "..ooSSmmmmmmmmmmSSoo..",
    "..oHLEEYYYYYYooSSoo...",
    "..oHLEYYkkYYodddmHo...",
    "..oHLEYYkkYodddgGmo...",
    "..oHLEYYYYodddgGGmo...",
    "..oHLEYYYodddgGGlmo...",
    "..oHLEYYoodddGGllmo...",
    "..ooSSmmmoddGGlGgoo...",
    "..oHLYYYYmmdGGllGgo...",
    "..oHLYyyyyddGGlGggo...",
    "..oHbyyyyyyGGllGggoo..",
    ".ooHbbbbbbGGllGgggGoo.",
    "oggGmmmmmmGllGgggGGggo",
    "ogGGlGddddGGlGgggGGlgo",
    ".ogGGllGGGGllGGGGlGgo.",
    "..oogggggGGGGgggggoo..",
    "....oooooooooooooo....",
])

WASTE_BARREL_SPEC: dict[str, Any] = {
    "name": "waste_barrel",
    "title": "Radioactive Waste Barrel",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 2,
    "frame_durations_ms": [100, 100],
    "tags": [
        {"name": "intact", "from": 1, "to": 1},
        {"name": "broken", "from": 2, "to": 2},
    ],
    "layers": [
        make_layer("barrel", True, BARREL_LEGEND, [BARREL_INTACT, BARREL_BROKEN]),
    ],
}

# ==============================================================================
# 11. Radiation Collector (radiation_collector.aseprite) — 3/4-fixture, 5 frames
#     Heavy industrial plasma-ionization collector: static housing + animated plasma tube & LED.
#     Tags: off(f1), active(f2..f5 @ 200ms)
# ==============================================================================
COLLECTOR_HOUSING_LEGEND = {
    "o": P["M1"],
    "d": P["M2"],
    "m": P["M3"],
    "l": P["M4"],
    "p": P["M5"],
    "h": P["M6"],
    "H": P["M7"],
    "s": P["S6"],
    "S": P["S7"],
    "y": P["EY2"],
    "Y": P["EY3"],
    "c": P["CU3"],
    "C": P["CU4"],
}

COLLECTOR_ACTIVE_LEGEND = {
    "a": P["G1"],     # dormant dark glass chamber
    "g": P["G2"],     # dormant mid glass
    "G": P["G3"],     # glass specular rim
    "0": P["M2"],     # dark off coil
    "1": P["FR2"],    # off/standby LED
    "v": P["SV3"],    # plasma dark violet
    "p": P["PG1"],    # plasma magenta mid
    "P": P["PG2"],    # plasma bright pink-violet
    "w": P["NW"],     # ionization core arc
    "k": P["SIG_G"],  # active green status LED
    "c": P["SIG_C"],  # telemetry amber pip
}

# 24x26 collector housing centered at (4, 3)
COLLECTOR_HOUSING = place(4, 3, [
    "..oooooooooooooooooooo..",
    ".oHSSSSSSSSSSSSSSSSSSHo.",
    ".oHhhpppppppppppppphhHo.",
    "oHhhpddddddddddddddphhHo",
    "oHhhpd............dphhHo",
    "oHhhpd............dphhHo",
    "oHhhpd............dphhHo",
    "oHhhpd............dphhHo",
    "oHhhpd............dphhHo",
    "oHhhpd............dphhHo",
    "oHhhpd............dphhHo",
    "oHhhpd............dphhHo",
    "oHhhpddddddddddddddphhHo",
    "oHHhhSSSSSSSSSSSSSShhHHo",
    "oHppppYYYYYYYYYYYYppppHo",
    "oHppCCyyyyyyyyyyyyCCppHo",
    "oHppccppppppppppppccppHo",
    "oHlllllllddddddlllllllHo",
    "oHllmmllld....dlllmmllHo",
    "oHllmmllld....dlllmmllHo",
    "oHlllllllddddddlllllllHo",
    "ommmmmmmmmmmmmmmmmmmmmmo",
    "odmmmmmmmmmmmmmmmmmmmmmo",
    "odddmmddddddddddddmmdddo",
    ".ooooddddddddddddddoooo.",
    "....oooooooooooooooo....",
])

def _collector_fx(chamber_rows: list[str], panel_rows: list[str]) -> list[str]:
    """Place 12x8 chamber contents at (10, 7) and 4x2 control LEDs at (14, 21)."""
    canvas = [["."] * 32 for _ in range(32)]
    for dy, row in enumerate(chamber_rows):
        for dx, ch in enumerate(row):
            if ch != ".":
                canvas[7 + dy][10 + dx] = ch
    for dy, row in enumerate(panel_rows):
        for dx, ch in enumerate(row):
            if ch != ".":
                canvas[21 + dy][14 + dx] = ch
    return ["".join(r) for r in canvas]

COLLECTOR_FX_OFF = _collector_fx([
    "GGGGGGGGGGGG",
    "gGGggggggGGg",
    "gg00gggg00gg",
    "ga00aaaa00ag",
    "ga00aaaa00ag",
    "gg00gggg00gg",
    "aaaaaaaaaaaa",
    "aaaaaaaaaaaa",
], [
    "1100",
    "1100",
])

COLLECTOR_FX_ACT = [
    _collector_fx([
        "GGGGGGGGGGGG",
        "pPPPPPPPPPPp",
        "ppwwppppppvp",
        "pPwwPPppvvpp",
        "ppPPppvvppvp",
        "vppppvvvvvvp",
        "vvvvvvvvvvvv",
        "vvvppppppvvv",
    ], [
        "kkcc",
        "kk00",
    ]),
    _collector_fx([
        "GGGGGGGGGGGG",
        "pPPPPPPPPPPp",
        "ppppwwppppvp",
        "ppPPwwPPvvpp",
        "vpPPppPPppvp",
        "vppppvvvvvvp",
        "vvvvvvvvvvvv",
        "vvppppppppvv",
    ], [
        "kk00",
        "kkcc",
    ]),
    _collector_fx([
        "GGGGGGGGGGGG",
        "pPPPPPPPPPPp",
        "ppppppwwppvp",
        "ppvvPPwwPPpp",
        "vpppPPppPPvp",
        "vvvvpppppvvp",
        "vvvvvvvvvvvv",
        "vvvppppppvvv",
    ], [
        "kkcc",
        "kk00",
    ]),
    _collector_fx([
        "GGGGGGGGGGGG",
        "pPPPPPPPPPPp",
        "ppppppppwwvp",
        "ppvvppPPwwPp",
        "vpppppPPppvp",
        "vvvvvvvvppvp",
        "vvvvvvvvvvvv",
        "vvvvppppvvvv",
    ], [
        "kk00",
        "kkcc",
    ]),
]

RADIATION_COLLECTOR_SPEC: dict[str, Any] = {
    "name": "radiation_collector",
    "title": "Radiation Collector",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 5,
    "frame_durations_ms": [100, 200, 200, 200, 200],
    "tags": [
        {"name": "off", "from": 1, "to": 1},
        {"name": "active", "from": 2, "to": 5, "direction": "forward"},
    ],
    "layers": [
        make_layer("housing", False, COLLECTOR_HOUSING_LEGEND, [COLLECTOR_HOUSING] * 5),
        make_layer("chamber_and_leds", True, COLLECTOR_ACTIVE_LEGEND, [COLLECTOR_FX_OFF] + COLLECTOR_FX_ACT),
    ],
}

# ==============================================================================
# 12. Radioisotope Generator / RTG (rtg.aseprite) — 3/4-fixture, 5 frames
#     Finned spacecraft-style cylindrical RTG tower on heavy bolted base with copper bus.
#     Tags: idle(f1), active(f2..f5 @ 200ms)
# ==============================================================================
RTG_HOUSING_LEGEND = {
    "o": P["M1"],
    "d": P["M2"],
    "m": P["M3"],
    "l": P["M4"],
    "p": P["M5"],
    "h": P["M6"],
    "H": P["M7"],
    "s": P["S6"],
    "S": P["S7"],
    "c": P["CU2"],
    "C": P["CU4"],
    "K": P["CU5"],
    "y": P["EY2"],
    "Y": P["EY3"],
    "E": P["EY4"],
}

RTG_CORE_LEGEND = {
    "0": P["M2"],     # cold dark vent
    "1": P["M3"],     # cold dim vent
    "d": P["EO1"],    # warm decay heat dark orange
    "o": P["EO2"],    # warm decay heat mid orange
    "O": P["EO3"],    # warm decay heat bright orange
    "y": P["EY4"],    # hot thermocouple core
    "g": P["SIG_G"],  # active power output LED
    "c": P["SIG_C"],  # thermal load pip
}

# 22x26 RTG finned generator tower at (5, 3)
RTG_HOUSING = place(5, 3, [
    "......oooooooooo......",
    ".....oHSSSSSSSSHo.....",
    "....oHhhppppppphHo....",
    "..ooHhhpddddddphhHoo..",
    ".oHSSmmpd....dpmmSSHoo",
    ".oHllmmpd....dpmmllHo.",
    "..ooHhhpddddddphhHoo..",
    ".oHSSmmpd....dpmmSSHoo",
    ".oHllmmpd....dpmmllHo.",
    "..ooHhhpddddddphhHoo..",
    ".oHSSmmpd....dpmmSSHoo",
    ".oHllmmpd....dpmmllHo.",
    "..ooHhhpddddddphhHoo..",
    "...oHhhpEEEEEEphhHo...",
    "...oHhhpYYYYYYphhHo...",
    "...oHhhpyyyyyyphhHo...",
    "..ooHHhKKKKKKKKhHHoo..",
    ".oHHhhpCCppppCCphhHHo.",
    "oHHpppccppppppccpppHHo",
    "oHpppllllddddllllpppHo",
    "oHppplllld..dllllpppHo",
    "oHppplllld..dllllpppHo",
    "ommmmmmmmddddmmmmmmmmo",
    "odmmmmmmmmmmmmmmmmmmmo",
    ".oddddddddddddddddddo.",
    "..oooooooooooooooooo..",
])
# Clean exact right-edge symmetry on rows 4, 7, 10:
RTG_HOUSING = place(5, 3, [
    "......oooooooooo......",
    ".....oHSSSSSSSSHo.....",
    "....oHhhppppppphHo....",
    "..ooHhhpddddddphhHoo..",
    ".oHSSmmpd....dpmmSSHo.",
    ".oHllmmpd....dpmmllHo.",
    "..ooHhhpddddddphhHoo..",
    ".oHSSmmpd....dpmmSSHo.",
    ".oHllmmpd....dpmmllHo.",
    "..ooHhhpddddddphhHoo..",
    ".oHSSmmpd....dpmmSSHo.",
    ".oHllmmpd....dpmmllHo.",
    "..ooHhhpddddddphhHoo..",
    "...oHhhpEEEEEEphhHo...",
    "...oHhhpYYYYYYphhHo...",
    "...oHhhpyyyyyyphhHo...",
    "..ooHHhKKKKKKKKhHHoo..",
    ".oHHhhpCCppppCCphhHHo.",
    "oHHpppccppppppccpppHHo",
    "oHpppllllddddllllpppHo",
    "oHppplllld..dllllpppHo",
    "oHppplllld..dllllpppHo",
    "ommmmmmmmddddmmmmmmmmo",
    "odmmmmmmmmmmmmmmmmmmmo",
    ".oddddddddddddddddddo.",
    "..oooooooooooooooooo..",
])

def _rtg_fx(v1: list[str], v2: list[str], v3: list[str], leds: list[str]) -> list[str]:
    """Place three 4x2 fin vents at x=14, y=7/10/13 and 2x2 status LED at (15, 23)."""
    canvas = [["."] * 32 for _ in range(32)]
    for y0, vent in ((7, v1), (10, v2), (13, v3)):
        for dy, row in enumerate(vent):
            for dx, ch in enumerate(row):
                if ch != ".":
                    canvas[y0 + dy][14 + dx] = ch
    for dy, row in enumerate(leds):
        for dx, ch in enumerate(row):
            if ch != ".":
                canvas[23 + dy][15 + dx] = ch
    return ["".join(r) for r in canvas]

RTG_FX_IDLE = _rtg_fx(
    ["0110", "0000"],
    ["0110", "0000"],
    ["0110", "0000"],
    ["11", "00"],
)
RTG_FX_ACT = [
    _rtg_fx(["oOOo", "doOd"], ["oOyo", "doOd"], ["doOd", "dddd"], ["gg", "cc"]),
    _rtg_fx(["oOyo", "oOOo"], ["oOOo", "doOd"], ["oOOo", "doOd"], ["gg", "gg"]),
    _rtg_fx(["oOOo", "doOd"], ["oOOo", "doOd"], ["oOyo", "oOOo"], ["gg", "cc"]),
    _rtg_fx(["doOd", "dddd"], ["oOyo", "oOOo"], ["oOOo", "doOd"], ["gg", "gg"]),
]

RTG_SPEC: dict[str, Any] = {
    "name": "rtg",
    "title": "Radioisotope Thermoelectric Generator",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 5,
    "frame_durations_ms": [100, 200, 200, 200, 200],
    "tags": [
        {"name": "idle", "from": 1, "to": 1},
        {"name": "active", "from": 2, "to": 5, "direction": "forward"},
    ],
    "layers": [
        make_layer("housing", False, RTG_HOUSING_LEGEND, [RTG_HOUSING] * 5),
        make_layer("core_and_leds", True, RTG_CORE_LEGEND, [RTG_FX_IDLE] + RTG_FX_ACT),
    ],
}

# ==============================================================================
# 13. Radiation Grenade (rad_grenade.aseprite) — 3/4-fixture, 3 frames
#     Compact radiological dispersal canister: idle(f1), armed(f2..f3 @ 100ms).
# ==============================================================================
GRENADE_BODY_LEGEND = {
    "o": P["M1"],
    "d": P["M2"],
    "m": P["M3"],
    "l": P["M4"],
    "p": P["M5"],
    "h": P["M6"],
    "s": P["S6"],
    "S": P["S7"],
    "y": P["EY2"],
    "Y": P["EY3"],
    "H": P["EY4"],
}

GRENADE_IND_LEGEND = {
    "g": P["SG3"],
    "G": P["SG4"],
    "a": P["SIG_G"],
    "c": P["SIG_C"],
    "r": P["FR4"],
    "f": P["SIG_F"],
}

# 12x16 grenade centered at (10, 8)
GRENADE_BODY = place(10, 8, [
    "....ooooo...",
    "...oSSssSo..",
    "..oSsoosSpo.",
    "..oHhhppppo.",
    ".oHhhpppppo.",
    ".oHYYYYYYHo.",
    ".oHyyyyyyHo.",
    ".oHp....pHo.",
    ".oHp....pHo.",
    ".oHppddppHo.",
    ".oHYYYYYYHo.",
    ".oHllllllHo.",
    ".ommmmmmmmo.",
    "..oddddddo..",
    "...oooooo...",
    "............",
])

GRENADE_IND_IDLE = place(14, 15, [
    "gGGg",
    "gggg",
])
GRENADE_IND_ARM1 = place(14, 15, [
    "fFFf".lower(),
    "acca",
])
GRENADE_IND_ARM2 = place(14, 15, [
    "crrC".lower(),
    "fggf",
])
# Keep exact legend keys:
GRENADE_IND_ARM1 = place(14, 15, [
    "ffff",
    "acca",
])
GRENADE_IND_ARM2 = place(14, 15, [
    "crrc",
    "faaf",
])

RAD_GRENADE_SPEC: dict[str, Any] = {
    "name": "rad_grenade",
    "title": "Radiation Grenade",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 3,
    "frame_durations_ms": [100, 100, 100],
    "tags": [
        {"name": "idle", "from": 1, "to": 1},
        {"name": "armed", "from": 2, "to": 3, "direction": "forward"},
    ],
    "layers": [
        make_layer("body", False, GRENADE_BODY_LEGEND, [GRENADE_BODY] * 3),
        make_layer("indicator", True, GRENADE_IND_LEGEND, [GRENADE_IND_IDLE, GRENADE_IND_ARM1, GRENADE_IND_ARM2]),
    ],
}

# ==============================================================================
# 14. Hidden Emitter (hidden_emitter.aseprite) — 3/4-fixture, 2 frames
#     Disguised as an ordinary mundane station relay/junction module (disguised f1);
#     housing vent slid open exposing hot radioisotope capsule (exposed f2).
# ==============================================================================
EMITTER_LEGEND = {
    "o": P["M1"],
    "d": P["M2"],
    "m": P["M3"],
    "l": P["M4"],
    "p": P["M5"],
    "h": P["M6"],
    "H": P["M7"],
    "s": P["S5"],
    "S": P["S6"],
    "W": P["S7"],
    "e": P["EO2"],
    "E": P["EO3"],
    "Y": P["EY4"],
    "r": P["FR4"],
}

# Disguised ordinary 16x14 maintenance relay puck at (8, 9)
EMITTER_DISGUISED = place(8, 9, [
    "..oooooooooooo..",
    ".oHWWWWWWWWWWHo.",
    "oHhhSSSSSSSShhHo",
    "oHhpppppppppphHo",
    "oHppddppppddppHo",
    "oHppmmmmmmmmppHo",
    "oHppddddddddppHo",
    "oHppmmmmmmmmppHo",
    "oHpllllllllllpHo",
    "oHplllmmlllllpHo",
    "ommmmmmmmmmmmmmo",
    "oddddddddddddddo",
    ".oooooooooooooo.",
    "................",
])

# Exposed emitter: center shutter cracked open showing glowing radioisotope core + red pip
EMITTER_EXPOSED = place(8, 9, [
    "..oooooooooooo..",
    ".oHWWWWWWWWWWHo.",
    "oHhhSSSSSSSShhHo",
    "oHhpppppppppphHo",
    "oHppddppppddppHo",
    "oHppddYYYYddppHo",
    "oHppdeEEEEedppHo",
    "oHppdeEEEEedppHo",
    "oHplllrrlllllpHo",
    "oHplllrrlllllpHo",
    "ommmmmmmmmmmmmmo",
    "oddddddddddddddo",
    ".oooooooooooooo.",
    "................",
])

HIDDEN_EMITTER_SPEC: dict[str, Any] = {
    "name": "hidden_emitter",
    "title": "Hidden Radiation Emitter",
    "profile": "3/4-fixture",
    "width": 32,
    "height": 32,
    "frame_count": 2,
    "frame_durations_ms": [100, 100],
    "tags": [
        {"name": "disguised", "from": 1, "to": 1},
        {"name": "exposed", "from": 2, "to": 2},
    ],
    "layers": [
        make_layer("module", True, EMITTER_LEGEND, [EMITTER_DISGUISED, EMITTER_EXPOSED]),
    ],
}

SPRITES: list[dict[str, Any]] = [
    WASTE_BARREL_SPEC,
    RADIATION_COLLECTOR_SPEC,
    RTG_SPEC,
    RAD_GRENADE_SPEC,
    HIDDEN_EMITTER_SPEC,
]
