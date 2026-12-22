# Hand points: giving a new body hands

A body of any size holds the pack's ordinary in-hand pictures, with no art per
item. The body's art paints a point in each fist, the in-hand art has a point
`grip`, and the engine lays one on the other. The devils are the worked example.

[rig-marks-guide.md](rig-marks-guide.md) shows how to paint a point. The
engine's `docs/content-schema/rigs.md` owns the `rig` block and
`docs/assets/rig-marks.md` the marks and sidecars.

This works for a body drawn as **one picture**. The human and the android are
drawn from parts (`looks`): their hands stay where tg drew them, ordered by
`held_behind`, and they may not bind a hand point.

## 1. Paint the fists

Add two point layers, `@point:hand_l` and `@point:hand_r`, one red pixel each
in the middle of the fist. Left and right are the BODY's: facing south, its
left hand is on the right of the picture.

- Paint both on every frame that should show a held item, in all four facings.
  Where a picture has no point, the item is still held but not drawn. The
  devils' death pictures have none.
- The client turns a lying or dead body a quarter turn clockwise. Bake an
  upright death picture turned back, as the devils' rows in
  `assets/sprites/95-originals.ron` do.
- Layer order is draw order. Put the point under the art where the body hides
  its hands (facing north) and above it elsewhere, with two layers of one name.
- `assets/originals/art/mobs/devil_hands.lua` paints both devils' points from
  one table. Change the table and rerun it.

## 2. Bind them in the body plan

```luau
graspers = { "left_grasper", "right_grasper" },
rig = {
    points = {
        hand_l = { hand = "left_grasper", plug = "grip" },
        hand_r = { hand = "right_grasper", plug = "grip" },
    },
},
```

List the left grasper first: an item's `inhand_sprite` is `{ left, right }` in
grasper order. `plug` names the item's own point. The devils' plan is
`content/lib/devil.luau`.

## 3. Give new in-hand art its grip

A tg in-hand sheet has no layers to paint on, so files under
`assets/originals/rigs/held/`, listed in `assets/sprites.ron`, name the pixel:

| File | Marks |
| --- | --- |
| `left.ron`, `right.ron` | every tg left-hand and right-hand sheet the pack bakes |
| `first_party.ron` | our tools and suit with `held_l` and `held_r` tags |
| `phase_lance.ron`, `lead_glass.ron` | our art with in-hand tags of other names |

In-hand art is drawn over tg's human at no offset, so its grip is a pixel of
that human's hand (`human_l_hand` and `human_r_hand` in tg's
`icons/mob/human/bodyparts_greyscale.dmi`), whatever the item:

| Hand | south | north | east | west |
| --- | --- | --- | --- | --- |
| left | 22,20 | 8,20 | 20,20 | 17,20 |
| right | 8,20 | 22,20 | 13,20 | 11,20 |

- **A new tg sheet:** add its path to `left.ron` or `right.ron`. The bake
  refuses a listed sheet that no sprite uses.
- **New art of our own:** paint `@point:grip` at the pixel above, or add the
  file to a sidecar. One sprite may not have both.
- An item without a grip lands by its picture's center, which looks wrong in
  any hand.

## 4. Check it

```sh
cargo run -p xtask -- rig-sheet devil_attack --out "$LUNATIC_PACK/target/devil.png"
cargo run -p xtask -- explain-sprite held_wrench_l
```

`tests/bodies/devils_test.luau` pins where the fists are, and
`tests/fixtures/devil-hands/` puts a tool in each one.
