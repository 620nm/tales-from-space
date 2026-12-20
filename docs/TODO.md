# Tales from Space — owed work

Work this pack still owes, one `##` entry per item: the problem with code
pointers, then a `Done:` paragraph that is the acceptance criterion. Finished
work is deleted, not archived. Entries that wait on the engine say "once the
engine offers X"; engine contracts are the engine's `docs/…`.

## Vital organs: heart failure and brain removal

`content/operations/repair_heart.luau`, `content/items/anatomy/organ_heart.luau`,
`content/items/surgery/defib.luau` and `content/bodies/human.luau` treat a
missing heart as death.

Done: a missing heart is total heart failure. Oxygen damage accrues over time
and the body dies only if the operator is too slow; paddles are needed only
then (tg `life.dm:789-796`, `heart/_heart.dm:113-160`). The grace is an
`arrest_grace_s` knob on the heart, once the engine offers it. Removing the
brain is instant death that severs mind from body, and always needs paddles.

## Aim groupings and absent parts

`content/part_tree.luau` and `content/bodies/human.luau` (`target_slot`) lay
out the numbered target keys, but the engine assumes an aimed part exists.

Done: the pack defines its target groupings and declares what happens when
an aimed part is absent on the target's body plan, with a spec for a target
that lacks the aimed part.

## Speech stacking

`ui/voice.ts` and `ui/world-overlays.ts` stack each speaker's bounded queue
vertically inside an entity-anchored `rune-stack` column (newest nearest the
speaker, older lines pushed upward with per-bubble expiry);
`ui/fixtures/hover/speech-stack.json`, `tools/test-speech-stacking.mjs` and
`tools/ui-geometry-check.mjs` cover the contract, leaving only the GPUI
`ui_shot` acceptance capture.

Done: `ui_shot` baselines are recorded and reviewed for
`ui/fixtures/hover/speech-stack.json` (and refreshed for `speech-spawn` and
`speech-expiry`) with `ui-shots` green.

## Freezer organ preservation

`content/structures/furniture/freezer.luau` no longer preserves organs; tg
holds organs frozen in a freezer (`code/modules/surgery/organs/_organ.dm:159-171`).
`content/lib/closets/chamber_watch.luau` holds a corpse's seated organs in a
cadaver chamber; a loose organ in any holder has no hold.

Done: the organ-decay timer that follows the P16 container work reads the
holder's cold state, so organs in a freezer do not decay, with a spec in
`tests/closets/blood_freezer_test.luau`.
