# Rig marks: art that carries its own points, areas and moments

How to paint marks into an Aseprite original so the game can set a thing on
your art, throw sparks from it and act on a frame of it. No coordinates or
frame numbers leave your file: scripts use the names you paint.

The engine's `docs/assets/rig-marks.md` is the full contract, limits and
refusals included. [aseprite-documents.md](aseprite-documents.md) covers the
layers and tags of the art itself.

## Start from the template

Save a copy of
[rig_template.aseprite](../../assets/originals/art/templates/rig_template.aseprite)
under `assets/originals/art/`. It holds one mark of each kind between two art
layers, an `idle` tag and an `act` tag, and the pack palette with two swatches
added at the end: mark red `#FF0000` and mark green `#00FF00`. To add marks to
existing art, add layers with these names instead.

`rig_template.lua` beside it writes the file:
`aseprite -b --script rig_template.lua`. Change the script, not the file.

## The three marks

A mark is an ordinary layer named `@kind:name`. Names use `a-z`, `0-9` and
`_`. A mark layer never reaches the picture, whether it is visible or hidden.

| Layer | Paint | Says |
| --- | --- | --- |
| `@point:bed` | one red pixel | here is where a thing sits |
| | and optionally one green pixel | it aims from red to green |
| `@region:sparks` | any pixels | effects come out of this area |
| `@cue:strike` | any pixel, on one frame | this frame's start is the moment |

- **Red is exactly `#FF0000` and green exactly `#00FF00`.** A point layer holds
  one red pixel and at most one green, and no other color. Use the Pencil at
  1 px, never a soft brush. Put green far from red for a finer angle.
- A region keeps its colors. An effect can take each spark's color from the
  pixel it starts on, so paint the hot middle lighter than the ends.
- A cue's pixels mean nothing beyond being there. A block in the corner is
  easy to spot in the timeline.

## Animate a mark

Move or repaint the mark on each frame, as you would art. A linked cel counts
as painted, so link the frames where a mark holds still.

A frame with no paint has no mark. With no point, the thing that sits there is
not drawn. With no region, nothing comes out. Paint a point on every frame
where its thing should show, in **every** tag: the idle picture needs one too.

## Draw order is layer order

The thing is drawn where its point layer sits in the stack. Art layers below
the point go under it, and art layers above go over it. To change sides partway
through an animation, add the same `@point:name` layer a second time at the
other height, and paint only one of the two on each frame.

**Art above a point is clear or opaque.** Where it covers art below the point,
each pixel is alpha 0 or 255. Keep glass and glow in the layers under the
point, or over nothing. Every layer in a file with marks uses the Normal blend
mode, and no cel has a z-index.

## Facings

Tags that are facings of one picture (`-s`, `-n`, `-e`, `-w`) carry the same
mark names, the same number of frames, the same frame times and their cues on
the same frames. Only positions differ, so turning around never moves a moment.

## Look at the marks

From the engine checkout, with `LUNATIC_PACK` set to this pack, once the
sprite has a row in an `assets/sprites/*.ron` roster:

```sh
cargo run -p xtask -- explain-sprite crusher_strike
cargo run -p xtask -- rig-sheet crusher_strike --out "$LUNATIC_PACK/target/crusher.png"
```

`explain-sprite` lists the marks. `rig-sheet` draws every frame at 8x with
points as crosses, aims as lines, regions as tints and cues as squares at the
top right, and prints which color is which. A mark painted wrongly stops the
bake, and the error names the file and layer, and the tag and frame when the
fault is in one.

## Worked example: the crusher

`assets/originals/art/machines/crusher.aseprite`, 32x64, is an upper piston
that strikes a lower one. Bottom to top:

| Layer | Why it sits there |
| --- | --- |
| `frame` | the housing, one image linked across every frame |
| `lower_piston` | under the load it carries |
| `@point:bed` | the load is drawn here: over the lower piston, under the ram |
| `@region:sparks` | the contact line, two rows across the ram's lower edge |
| `upper_piston` | the ram, so it covers the load when it lands |
| `@cue:strike` | painted on the contact frame only |

`idle` is one still. `strike` is eight frames of 100 ms, played once:

| Frame | Art | Bed | Sparks | Cue |
| --- | --- | --- | --- | --- |
| 1 to 2 | the ram winds up and drops | 16,42 | | |
| 3 | contact | 16,42 | rows 50 to 51 | `strike` |
| 4 | both pistons sink 4 px | 16,46 | rows 54 to 55 | |
| 5 | recoil | 16,44 | rows 52 to 53 | |
| 6 to 8 | the ram returns | 16,42 | | |

- The bed point moves with the lower piston, so the load sinks with it.
- The ram hides the load on frames 3 to 5. The script swaps the load for scrap
  on the cue, where nobody can see the swap.
- The last frame equals the idle picture. A finished animation holds its last
  frame until the next one starts, so make that frame a good place to wait.
- A load is centered on the bed point. Leave room for a 32x32 item, or have
  the item paint a point of its own to land there instead.

## Hand it over

Give the programmer the sprite names and the mark names. They connect them in
the prototype's `rig` block (the engine's `docs/content-schema/rigs.md`). The
crusher's is `content/structures/process/crusher.luau`:

```luau
rig = {
    points = { bed = { seat = "load" } },
    cues = { strike = { effect = "lunatic/tfs:crusher_sparks", notify = true } },
    plays = { strike = { duration_s = 1.2 } },
},
```

`plays` stretches the whole animation evenly to a length the pack picks. Your
frame times still set the rhythm: contact stays a quarter of the way in.
Without a `plays` row your times are the game's times, so tell someone before
you retime a finished animation. Renaming a mark breaks its `rig` block, and
the game refuses to load until both agree.
