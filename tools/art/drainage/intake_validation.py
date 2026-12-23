"""Validation rules for the intake hatch's 5-layer mouth caps."""

from __future__ import annotations

from typing import Any, Callable

INTAKE_KINDS: tuple[str, ...] = ("intake_mouth_caps",)


def _is_outer_3px_border(x: int, y: int) -> bool:
    return x < 3 or x >= 29 or y < 3 or y >= 29


def validate_intake_spec(
    spec: dict[str, Any],
    composite_frame: Callable[..., list[list[str | None]]],
    analyze_grid: Callable[[list[list[str | None]]], dict[str, Any]],
) -> dict[str, Any]:
    """Validate an intake fixture spec and return frame_stats and animated_px."""
    name = spec["name"]
    kind = spec["kind"]
    n_frames = int(spec["frame_count"])

    # Check layer-level lone pixels and token validity
    for layer in spec["layers"]:
        rows_list = layer["frames"] if "frames" in layer else [layer["rows"]]
        if len(rows_list) not in (1, n_frames):
            raise AssertionError(f"{name}/{layer['name']}: expected 1 or {n_frames} frames, got {len(rows_list)}")
        layer_spec = {
            "name": f"{name}/{layer['name']}",
            "width": 32,
            "height": 32,
            "layers": [layer],
        }
        for fi in range(len(rows_list)):
            l_grid = composite_frame(layer_spec, fi)
            if any(hx is not None for row in l_grid for hx in row):
                l_st = analyze_grid(l_grid)
                if l_st["lone_pixels"] != 0:
                    raise AssertionError(
                        f"{name}/{layer['name']} f{fi+1}: lone_pixels={l_st['lone_pixels']} != 0"
                    )

    all_frames: list[list[list[str | None]]] = []
    per_frame_stats: list[dict[str, Any]] = []

    for f in range(n_frames):
        full = composite_frame(spec, f)
        all_frames.append(full)
        st = analyze_grid(full)
        if st["lone_pixels"] != 0:
            raise AssertionError(f"{name} f{f+1}: lone_pixels={st['lone_pixels']} != 0")

        if st["pieces"] != 1:
            raise AssertionError(f"{name} f{f+1}: pieces={st['pieces']} != 1")

        if kind == "intake_mouth_caps":
            if n_frames != 20:
                raise AssertionError(f"{name}: expected 20 frames, got {n_frames}")
            if st["opaque_pixels"] != 15:
                raise AssertionError(f"{name} f{f+1}: expected 15px (5x3 collar), got {st['opaque_pixels']}")
            if sorted(st["bbox"][2:]) != [3, 5]:
                raise AssertionError(f"{name} f{f+1}: expected 5x3 or 3x5 bbox, got {st['bbox']}")
            for y in range(32):
                for x in range(32):
                    if full[y][x] is not None and not _is_outer_3px_border(x, y):
                        raise AssertionError(f"{name} f{f+1} ({x},{y}): collar pixel outside stationary 3px curb")

        per_frame_stats.append({k: v for k, v in st.items() if k != "boundary_swatches"})

    if kind == "intake_mouth_caps":
        seen_coords: dict[tuple[int, int], int] = {}
        for fi, grid in enumerate(all_frames):
            for y in range(32):
                for x in range(32):
                    if grid[y][x] is not None:
                        if (x, y) in seen_coords:
                            raise AssertionError(
                                f"{name}: frames f{seen_coords[(x, y)]+1} and f{fi+1} overlap at ({x},{y})"
                            )
                        seen_coords[(x, y)] = fi
        if len(seen_coords) != 300:
            raise AssertionError(f"{name}: expected 300 disjoint pixels across 20 frames, got {len(seen_coords)}")

    animated_px = 0
    if n_frames > 1 and any(tg["to"] > tg["from"] for tg in spec["tags"]):
        changed = {
            (x, y)
            for fi in range(1, n_frames)
            for y in range(32)
            for x in range(32)
            if all_frames[fi][y][x] != all_frames[0][y][x]
        }
        animated_px = len(changed)

    return {
        "frame_stats": per_frame_stats,
        "animated_px": animated_px,
    }
