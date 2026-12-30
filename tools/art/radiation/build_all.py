#!/usr/bin/env python3
"""Build, strictly audit, install, and render visual review boards for P136 radiation art."""
from __future__ import annotations

from pathlib import Path
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw

REPO = Path(__file__).resolve().parents[3]
SCRIPTS_DIR = Path("/home/josh/.agents/skills/tales-from-space-art/scripts")
BATCH_CLI = SCRIPTS_DIR / "aseprite_batch.py"
SPEC_DIR = Path(__file__).resolve().parent
SCRATCH = REPO / "target" / "art-scratch" / "radiation"
OUT_ROOT = SCRATCH / "out"
REVIEW_DIR = SCRATCH / "review"

if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))
if str(SPEC_DIR) not in sys.path:
    sys.path.insert(0, str(SPEC_DIR))

from dmi_refs import PINK_LEGEND, load_human_mannequin, load_station_backgrounds  # noqa: E402
from review_boards import _extract_ase_visuals  # noqa: E402
from spec_validator import rows_to_image  # noqa: E402

GROUPS: list[tuple[str, str]] = [
    ("instruments", "spec_instruments.py"),
    ("gear", "spec_gear.py"),
    ("shielding", "spec_shielding.py"),
    ("decon", "spec_decon.py"),
    ("uranium", "spec_uranium.py"),
    ("machinery_hazards", "spec_machinery_hazards.py"),
]

DEST_MAP: dict[str, str] = {
    "geiger_counter": "items/devices/geiger_counter.aseprite",
    "dose_badge": "items/devices/dose_badge.aseprite",
    "hidden_emitter": "items/devices/hidden_emitter.aseprite",
    "rad_suit": "items/gear/rad_suit.aseprite",
    "rad_hood": "items/gear/rad_hood.aseprite",
    "lead_box": "items/storage/lead_box.aseprite",
    "lead_sheet": "items/materials/lead_sheet.aseprite",
    "uranium_ore": "items/materials/uranium_ore.aseprite",
    "uranium_sheet": "items/materials/uranium_sheet.aseprite",
    "rad_grenade": "items/weapons/rad_grenade.aseprite",
    "radiation_alarm": "machines/radiation_alarm.aseprite",
    "shower": "machines/shower.aseprite",
    "radiation_collector": "machines/radiation_collector.aseprite",
    "rtg": "machines/rtg.aseprite",
    "lead_shutter": "structures/lead_shutter.aseprite",
    "uranium_door": "structures/uranium_door.aseprite",
    "uranium_window_dir": "structures/uranium_window_dir.aseprite",
    "waste_barrel": "structures/waste_barrel.aseprite",
    "lead_wall": "turf/lead_wall.aseprite",
    "uranium_wall": "turf/uranium_wall.aseprite",
    "uranium_floor": "turf/uranium_floor.aseprite",
    "uranium_window": "turf/uranium_window.aseprite",
}


def run_step(cmd: list[str]) -> None:
    print("+", " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True)


def to_rec709_gray(im: Image.Image) -> Image.Image:
    rgba = im.convert("RGBA")
    raw = rgba.tobytes()
    out = bytearray(len(raw))
    for i in range(0, len(raw), 4):
        r, g, b, a = raw[i : i + 4]
        y = max(0, min(255, int(round(0.2126 * r + 0.7152 * g + 0.0722 * b))))
        out[i : i + 4] = bytes((y, y, y, a))
    return Image.frombytes("RGBA", rgba.size, bytes(out))


def render_master_boards() -> list[Path]:
    """Render two high-res inspection boards: states/context board and worn/smooth showcase."""
    REVIEW_DIR.mkdir(parents=True, exist_ok=True)
    bgs = load_station_backgrounds()
    bg_floor = bgs["floor"].convert("RGBA")
    bg_dark = bgs["dark"].convert("RGBA")
    bg_wall = bgs["wall"].convert("RGBA")
    mannequin = load_human_mannequin()

    art_root = REPO / "assets" / "originals" / "art"
    vis_cache: dict[str, dict] = {}
    for name, rel in DEST_MAP.items():
        p = art_root / rel
        if p.exists():
            vis_cache[name] = _extract_ase_visuals(p)

    def get_tag_frame(name: str, tag_name: str, offset: int = 0) -> Image.Image:
        v = vis_cache[name]
        for tg in v["tags"]:
            if tg["name"] == tag_name:
                f = min(tg["to"], tg["from"] + offset)
                return v["frame_images"][f].convert("RGBA")
        raise KeyError(f"{name}: tag {tag_name!r} not found")

    # Board 1: Every state & animation frame on station floor + dark floor + Rec.709 greyscale
    items_1: list[tuple[str, Image.Image, Image.Image]] = [
        ("geiger_off", get_tag_frame("geiger_counter", "off"), bg_floor),
        ("geiger_idle", get_tag_frame("geiger_counter", "idle"), bg_floor),
        ("geiger_low", get_tag_frame("geiger_counter", "low"), bg_floor),
        ("geiger_med", get_tag_frame("geiger_counter", "med"), bg_floor),
        ("geiger_high", get_tag_frame("geiger_counter", "high"), bg_floor),
        ("geiger_ext_f1", get_tag_frame("geiger_counter", "extreme", 0), bg_floor),
        ("geiger_ext_f2", get_tag_frame("geiger_counter", "extreme", 1), bg_floor),
        ("dose_badge", get_tag_frame("dose_badge", "idle"), bg_floor),
        ("badge_warn", get_tag_frame("dose_badge", "warn"), bg_floor),
        ("badge_exp", get_tag_frame("dose_badge", "exposed"), bg_floor),
        ("alarm_off", get_tag_frame("radiation_alarm", "off-s"), bg_wall),
        ("alarm_norm", get_tag_frame("radiation_alarm", "normal-s"), bg_wall),
        ("alarm_warn1", get_tag_frame("radiation_alarm", "warning-s", 0), bg_wall),
        ("alarm_warn2", get_tag_frame("radiation_alarm", "warning-s", 1), bg_wall),
        ("alarm_haz1", get_tag_frame("radiation_alarm", "hazard-s", 0), bg_wall),
        ("alarm_haz2", get_tag_frame("radiation_alarm", "hazard-s", 1), bg_wall),
        ("rad_suit_item", get_tag_frame("rad_suit", "item"), bg_floor),
        ("rad_hood_item", get_tag_frame("rad_hood", "item"), bg_floor),
        ("lead_box", get_tag_frame("lead_box", "closed"), bg_floor),
        ("lead_box_open", get_tag_frame("lead_box", "open"), bg_floor),
        ("lead_sheet", get_tag_frame("lead_sheet", "idle"), bg_floor),
        ("uranium_ore", get_tag_frame("uranium_ore", "idle"), bg_floor),
        ("uranium_sheet", get_tag_frame("uranium_sheet", "idle"), bg_floor),
        ("uranium_floor", get_tag_frame("uranium_floor", "idle"), bg_dark),
        ("barrel_intact", get_tag_frame("waste_barrel", "intact"), bg_floor),
        ("barrel_broken", get_tag_frame("waste_barrel", "broken"), bg_floor),
        ("collector_off", get_tag_frame("radiation_collector", "off"), bg_floor),
        ("collector_on1", get_tag_frame("radiation_collector", "active", 0), bg_floor),
        ("collector_on3", get_tag_frame("radiation_collector", "active", 2), bg_floor),
        ("rtg_idle", get_tag_frame("rtg", "idle"), bg_floor),
        ("rtg_act1", get_tag_frame("rtg", "active", 0), bg_floor),
        ("rtg_act3", get_tag_frame("rtg", "active", 2), bg_floor),
        ("rad_grenade", get_tag_frame("rad_grenade", "idle"), bg_floor),
        ("rad_gren_arm1", get_tag_frame("rad_grenade", "armed", 0), bg_floor),
        ("rad_gren_arm2", get_tag_frame("rad_grenade", "armed", 1), bg_floor),
        ("emitter_disg", get_tag_frame("hidden_emitter", "disguised"), bg_floor),
        ("emitter_exp", get_tag_frame("hidden_emitter", "exposed"), bg_floor),
        ("shower_s_off", get_tag_frame("shower", "off-s"), bg_floor),
        ("shower_s_on1", get_tag_frame("shower", "on-s", 0), bg_floor),
        ("shower_s_on3", get_tag_frame("shower", "on-s", 2), bg_floor),
        ("shower_e_on1", get_tag_frame("shower", "on-e", 0), bg_floor),
        ("shower_n_on1", get_tag_frame("shower", "on-n", 0), bg_floor),
    ]

    cols = 7
    scale = 4
    tile = 32 * scale
    pad = 12
    row_h = tile + 22
    rows_n = (len(items_1) + cols - 1) // cols
    board1 = Image.new("RGBA", (cols * (tile + pad) + pad, rows_n * (row_h + pad) + pad + 28), (33, 35, 48, 255))
    dr1 = ImageDraw.Draw(board1)
    dr1.text((pad, 8), "P136 Radiation Art - Master States & In-Situ Review (4x)", fill=(230, 235, 245, 255))
    for idx, (lbl, im, bg) in enumerate(items_1):
        r, c = divmod(idx, cols)
        x0 = pad + c * (tile + pad)
        y0 = 28 + pad + r * (row_h + pad)
        comp = bg.copy()
        comp.alpha_composite(im)
        board1.alpha_composite(comp.resize((tile, tile), Image.Resampling.NEAREST), (x0, y0))
        dr1.text((x0, y0 + tile + 3), lbl, fill=(220, 226, 238, 255))
    b1_path = REVIEW_DIR / "master_states_board.png"
    board1.save(b1_path)

    # Board 2: Worn gear on human mannequin + smooth walls/windows/doors/shutters + Rec.709 greyscale strip
    items_2: list[tuple[str, Image.Image, Image.Image]] = []
    for d in ("s", "n", "e", "w"):
        man_im = rows_to_image(mannequin[d], PINK_LEGEND)
        both = man_im.copy()
        both.alpha_composite(get_tag_frame("rad_suit", f"worn-{d}"))
        both.alpha_composite(get_tag_frame("rad_hood", f"worn-{d}"))
        items_2.append((f"worn_rad_{d}", both, bg_floor))
    for d in ("s", "e"):
        man_im = rows_to_image(mannequin[d], PINK_LEGEND)
        held = man_im.copy()
        held.alpha_composite(get_tag_frame("rad_suit", f"held_l-{d}"))
        held.alpha_composite(get_tag_frame("rad_hood", f"held_r-{d}"))
        items_2.append((f"held_gear_{d}", held, bg_floor))

    items_2.extend([
        ("lead_wall-0", get_tag_frame("lead_wall", "0"), bg_dark),
        ("lead_wall-15", get_tag_frame("lead_wall", "15"), bg_dark),
        ("lead_wall-255", get_tag_frame("lead_wall", "255"), bg_dark),
        ("u_wall-0", get_tag_frame("uranium_wall", "0"), bg_dark),
        ("u_wall-15", get_tag_frame("uranium_wall", "15"), bg_dark),
        ("u_wall-255", get_tag_frame("uranium_wall", "255"), bg_dark),
        ("u_win-0", get_tag_frame("uranium_window", "0"), bg_floor),
        ("u_win-15", get_tag_frame("uranium_window", "15"), bg_floor),
        ("u_win_dir_s", get_tag_frame("uranium_window_dir", "uranium-s"), bg_floor),
        ("u_win_dir_e", get_tag_frame("uranium_window_dir", "uranium-e"), bg_floor),
        ("u_door_closed", get_tag_frame("uranium_door", "closed"), bg_floor),
        ("u_door_mid", get_tag_frame("uranium_door", "opening", 2), bg_floor),
        ("u_door_open", get_tag_frame("uranium_door", "open"), bg_floor),
        ("shutter_cl_s", get_tag_frame("lead_shutter", "closed-s"), bg_floor),
        ("shutter_mid_s", get_tag_frame("lead_shutter", "opening-s", 1), bg_floor),
        ("shutter_op_s", get_tag_frame("lead_shutter", "open-s"), bg_floor),
        ("shutter_cl_e", get_tag_frame("lead_shutter", "closed-e"), bg_floor),
        ("shutter_mid_e", get_tag_frame("lead_shutter", "opening-e", 1), bg_floor),
    ])

    cols2 = 6
    rows2 = (len(items_2) + cols2 - 1) // cols2
    # Add bottom Rec.709 greyscale row of 6 hero sprites
    heroes = [
        ("gray:geiger", get_tag_frame("geiger_counter", "med")),
        ("gray:alarm", get_tag_frame("radiation_alarm", "warning-s", 0)),
        ("gray:suit", get_tag_frame("rad_suit", "worn-s")),
        ("gray:barrel", get_tag_frame("waste_barrel", "broken")),
        ("gray:collector", get_tag_frame("radiation_collector", "active", 0)),
        ("gray:rtg", get_tag_frame("rtg", "active", 0)),
    ]
    total_rows2 = rows2 + 1
    board2 = Image.new("RGBA", (cols2 * (tile + pad) + pad, total_rows2 * (row_h + pad) + pad + 28), (33, 35, 48, 255))
    dr2 = ImageDraw.Draw(board2)
    dr2.text((pad, 8), "P136 Radiation Art - Worn Mannequin, Smooth Structures, Shutters & Rec.709 Grayscale (4x)", fill=(230, 235, 245, 255))
    for idx, (lbl, im, bg) in enumerate(items_2):
        r, c = divmod(idx, cols2)
        x0 = pad + c * (tile + pad)
        y0 = 28 + pad + r * (row_h + pad)
        comp = bg.copy()
        comp.alpha_composite(im)
        board2.alpha_composite(comp.resize((tile, tile), Image.Resampling.NEAREST), (x0, y0))
        dr2.text((x0, y0 + tile + 3), lbl, fill=(220, 226, 238, 255))
    for idx, (lbl, im) in enumerate(heroes):
        x0 = pad + idx * (tile + pad)
        y0 = 28 + pad + rows2 * (row_h + pad)
        comp = bg_floor.copy()
        comp.alpha_composite(im)
        g_im = to_rec709_gray(comp)
        board2.alpha_composite(g_im.resize((tile, tile), Image.Resampling.NEAREST), (x0, y0))
        dr2.text((x0, y0 + tile + 3), lbl, fill=(220, 226, 238, 255))

    b2_path = REVIEW_DIR / "master_wearable_structures_board.png"
    board2.save(b2_path)
    print(f"Wrote {b1_path}")
    print(f"Wrote {b2_path}")
    return [b1_path, b2_path]


def main() -> int:
    # 1. Pure-Python spec check across all modules
    spec_paths = [str(SPEC_DIR / fn) for _, fn in GROUPS]
    run_step([sys.executable, str(BATCH_CLI), "check", *spec_paths])

    # 2. Verify mannequin coverage for worn gear
    import spec_gear
    cov_errs = spec_gear.verify_mannequin_coverage()
    if cov_errs:
        print("MANNEQUIN COVERAGE FAILED:", cov_errs, file=sys.stderr)
        return 1
    print("[PASS] rad_suit + rad_hood mannequin coverage: 0 escaped pixels")

    # 3. Strict Aseprite build + audit per group
    for group_name, fn in GROUPS:
        out_dir = OUT_ROOT / group_name
        run_step([
            sys.executable,
            str(BATCH_CLI),
            "build",
            "--spec",
            str(SPEC_DIR / fn),
            "--out-dir",
            str(out_dir),
            "--strict",
        ])

    # 4. Copy audited .aseprite files into assets/originals/art/... and link repeated cels.
    art_root = REPO / "assets" / "originals" / "art"
    link_script = REPO / "tools" / "art" / "link_repeated_cels.lua"
    aseprite_bin = Path("/home/josh/.local/bin/aseprite")
    installed = 0
    for group_name, _ in GROUPS:
        ase_dir = OUT_ROOT / group_name / "aseprite"
        for ase_file in sorted(ase_dir.glob("*.aseprite")):
            rel = DEST_MAP.get(ase_file.stem)
            if rel is None:
                raise KeyError(f"Unmapped sprite {ase_file.stem!r}")
            dst = art_root / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ase_file, dst)
            if link_script.is_file() and aseprite_bin.is_file():
                subprocess.run(
                    [str(aseprite_bin), "-b", str(dst), "--script", str(link_script)],
                    check=True,
                    stdout=subprocess.DEVNULL,
                )
            installed += 1
            print(f"Installed {dst.relative_to(REPO)}")

    if installed != len(DEST_MAP):
        raise RuntimeError(f"Installed {installed} files, expected {len(DEST_MAP)}")

    # 5. Render master review boards
    render_master_boards()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
