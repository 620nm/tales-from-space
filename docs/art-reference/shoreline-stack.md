# Shoreline stack

*The `12f @ 200 ms` (`2.4 s`) four-strip surf of the planetary sea, section 5 of the
[terrestrial asset guide](terrestrial-asset-guide.md), whose tint and seam contracts it
follows.*

Planetary surf replaces manual 8-direction shoreline tiles (`tgstation`
`icons/turf/beach.dmi:beach`, `code/game/turfs/open/sand.dm:63-73`) with four synchronized
`12f @ 200 ms` (`2.4 s` loop) smooth strips. All four are one rung of the sea's matter
look: `ocean_body_smooth` is the shell's `still` and the other three are its `over`
strips, each `edges_only` with its own tint (the engine's `docs/looks/matter-rungs.md`
§1, §3). The client draws them in this order:

1. **The ground face under the sea.** A sea tile's bed draws its own ground face (a plain
   seabed tint from the bed profile, `content/terrain.luau` `face_tint`), joined like any
   ground. The seabed is unlisted in `blending` (`docs/turfs/ground.md`), so the shore's
   land tile draws its own edge over a seabed underlay. Nothing else lies under the water:
   no ocean dilated under ice, no rock joined across sea or ice.
2. **`ocean_body_smooth`**, on sea tiles only, joined to sea neighbors. Its nearshore
   alpha steps (`112 -> 168 -> 216 -> 255`) let the bed read through the shallows at the
   edge. A whole-sea tile draws the flat block.
3. **`ocean_backwash_smooth`**, **`ocean_swash_smooth`**, **`ocean_foam_lace_smooth`**, in
   that order, on the same sea tiles and joins. Blocks `0..3` carry the surf on the sea
   side of the shoreline; block `4` is empty in all three, and `edges_only` skips flat
   quadrants, so open sea draws no surf. Surf never draws over dry land: a land tile
   shows its own ground face, and the shoreline reads from the sea tile's edge.
   - backwash lays a dark wet-substrate soak (`#2B2B2B..#626262` across `@110`, `@78`
     and `@44` glaze, sheen and fringe tiers) as waves crest and drain;
   - swash sweeps a translucent tongue (`@96 -> @152 -> @204`) behind an unbroken curved
     `#FFFFFF` / `#EEEEEE` (`255`) lip along a harmonic cosine turnaround (`sym_cos`);
   - foam lace rolls a phase-offset secondary crest (`@168/@112`) and dissolves a `@58`
     foam veil behind the receding lip.
- One clock drives all four (`Atlas::loop_uv`), so equal frame counts and durations keep
  them in step with no engine work.
- **Turnaround & loop telemetry gates**: Across all 12 frames, every active junction tile
  requires `zero_delta_count == 0` (zero frozen transitions), step-to-step RGBA byte MAE
  ratio `max/min <= 3.0`, and seamless `F12 -> F1` loop closure `0.45 <= wrap_ratio <= 1.75`.
- The kit's biome plates (`plates/scene_compositor.py`) are art-review dioramas. Their
  extra compositing (shore underlays, joins across ocean and ice) is a picture aid, not
  the draw order above.
