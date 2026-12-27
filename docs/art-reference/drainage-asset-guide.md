# Drainage asset guide

The art rules behind the liquid fixtures (`floor_drain`, `scupper`, `sump_pump`) and the
multi-level intake (`intake_floor`, `intake_ceiling`, `intake_deep`, `intake_mouth_caps`). Core pack art
direction lives in [ART.md](../ART.md); the fixtures sit beside the air vents and
scrubbers and borrow their flat, subdued look. The specs and tools live in
[tools/art/drainage/README.md](../../tools/art/drainage/README.md), and `drainage_kit.py`
and `intake_validation.py` enforce the numbers below, except the intake's own:
the `lunatic-sprites` repository's `samples/intake-head` builds and checks those three files.

## 1. Roster

Sources are `assets/originals/art/machines/drainage/<name>.aseprite`, rostered in
[assets/sprites/23-drainage.ron](../../assets/sprites/23-drainage.ron)
and [assets/sprites/22-atmos-mouth-caps.ron](../../assets/sprites/22-atmos-mouth-caps.ron).

| Source | Frames | Tags | Atlas sprites |
|---|---|---|---|
| `floor_drain` | 5 | `idle`, `draining` | `floor_drain`, `floor_drain_draining` |
| `scupper` | 20 | `idle-<dir>`, `draining-<dir>` | `scupper` (flat), `scupper_<dir>`, `scupper_draining_<dir>` |
| `sump_pump` | 12 | `off-<dir>`, `pumping-<dir>`, `fault-<dir>` | `sump_pump_off_<dir>`, `sump_pump_pumping_<dir>`, `sump_pump_fault_<dir>` |
| `intake_floor` | 28 | `lowered`, `raising`, `raised`, `lowering`, `active` | `intake_floor_<tag>`, but `active` |
| `intake_ceiling`, `intake_deep` | 67 each | `retracted`, `hanging`, `pumping`, `arrive_down`, `depart_down`, `arrive_up`, `depart_up`, `pole`, `pole_down`, `pole_up` | `intake_ceiling_<tag>`, `intake_deep_<tag>` |
| `intake_mouth_caps` | 20 | `l1_1` .. `l5_8` | `pipe_cap_intake_l{1..5}_{1\|2\|4\|8}` |

`<dir>` is `n`, `s`, `e`, `w`, the suffix form the engine's `Directions` and `Anim` rows read
(`docs/assets/rosters.md`). Every canvas is 32×32 RGBA, the intake's 32×48 standing on its tile; every layer stays editable.
Each source follows [aseprite-documents.md](aseprite-documents.md): a static part is one
linked image, a blank frame has no cel, and a part drawn per face is one layer per face —
`<layer>_n`/`_s`/`_e`/`_w` on `scupper`, `<layer>_ew`/`_ns` on `sump_pump` (the spec's
`facings`).

The intake is one tall column seen through a 48-pixel window per level: `intake_floor` is
the hatch, `intake_ceiling` the level under it with the hatch's underside, and `intake_deep`
every level after that. `depart_down` on one level and `arrive_down` on the next start
together and meet on every frame. `content/structures/process/intake.luau` picks the clip for every
active cell, with `pumping` on the last one while the siphon runs. The `led` lamp layer and its `active` tag are not baked.

## 2. Seating

- **Compact floor fixtures** (`floor_drain`, `sump_pump`) span `19×19` at `x, y = 6..24`,
  centered on pixel 15, the footprint of `scrub_off`. That leaves y = 5 clear for a north
  mouth cap, so a pipe stub meets the body on every piping layer.
- **The floor drain** is 4-fold symmetric, so one picture serves every facing. It seats
  `mouth_cap = "scrub"`.
- **The sump pump** seats `mouth_cap = "vent"`. A solid steel manifold spine lies across the
  frame on the east and west facings (frames 1..6) and down it on the north and south
  facings (7..12), so a mouth always meets steel. The `e`/`w` tags share frames, as do
  `n`/`s`. Both axes keep the north-top lighting; the N-S axis is redrawn, never rotated.
- **The scupper** is drawn on the wall tile, against the edge beside the room: north `19×15`
  at (6, 17), south `19×14` at (6, 0), east `14×19` at (0, 6), west `14×19` at (18, 6). West
  mirrors east; no face is a plain rotation of another. Two 11 px `M1` slits run parallel
  to the wall on all four faces, as tg's `dirs=4` wallmounts do, over a 4-slot brass weir.
  The head roster's `offsets` displace `scupper_<dir>` and `scupper_draining_<dir>` by a
  whole tile (`±32`) toward the wall. The flat `scupper` carries no offset: it is what the
  fixture draws off its wall (the engine's `docs/construction/mounts.md`).
- **The intake's hatch** fills its tile, seen from straight above and lit evenly while shut;
  its outer `3 px` curb never moves, so pipe collars can sit on it. The head and the pole
  are in 3/4 view, centered and mirrored left to right.
- **Intake mouth caps** (`intake_mouth_caps`, `mouth_cap = "intake"`) seat `5×3` (`N`/`S`) or
  `3×5` (`E`/`W`) `S2..S6` structure-steel collars on the `3 px` stationary hatch curb across
  piping tracks `l1..l5` (`shift = (ch - 3) * 5`, track spans `3..7`, `8..12`, `13..17`,
  `18..22`, `23..27`), with zero pairwise pixel overlap across all 20 ports.

## 3. Value and palette

Colors come only from `docs/art-reference/palettes/tales-from-space.gpl`.

- **Flat like a vent (`floor_drain`, `scupper`, `sump_pump`).** Housing mean luma stays in
  `68..118`, maximum `148`, with 5 to 14 colors on a still frame and up to 18 on an animated
  one. Their outer perimeter uses step-2 or step-3 swatches, never black or a `*-1-outline`.
- **The intake** pairs warm ceramic concrete (`CE1..CE3`) with structural steel. The hatch
  has no brass; the head's knob, its cage bars and the pole's joints use the gold ramp
  (`gold-1-outline`..`gold-4`), as `liquid_pump` does. A mouth cap uses 5 colors (`S2..S6`).
- **North-top light.** The top of a body reads brighter than its bottom: a scupper by 2 to 42
  luma, a floor drain or sump pump by 2.5 to 38, and each
  `intake_mouth_caps` collar by at least 15.
- **Connected pieces and zero lone pixels.** Every frame has `lone_pixels == 0`. Every
  fixture and mouth cap frame is a single connected component (`pieces == 1`).

## 4. Animation

- Frame durations are multiples of 100 ms: the drain/scupper/pump flow loops run four frames
  at 200 ms; every intake clip runs at 100 ms, and one that
  moves the head a level lasts 12 frames.
- On `floor_drain`, `scupper`, and `sump_pump`, only the flow layer moves and stays inside a
  dark throat (luma under 36), changing 6 to 65 pixels across a loop.

## 5. Status lights

The `sump_pump` alone carries status LEDs: `off` lights none, `pumping` shows 1 to 4 subdued
teal pixels (`AT2`/`AT3`), and `fault` shows 1 to 4 subdued red pixels (`FR2..FR4`) and no
teal. The floor drain, the scupper and the mouth caps carry no LED pixels.
