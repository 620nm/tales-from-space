-- Declared visual effects (the engine's docs/luau-api/effects.md).
-- Loaded before `content/main.luau` so handlers can emit them by id
-- through `sim.visual.emit`.

-- Detonation choreography (`content/lib/blast.luau`): flash peaks first and
-- shortest, ring and sparks follow, shake and glow decay together, and the
-- nine-frame explosion sprite plays once on the blast tile. Sized blasts
-- scale each layer up to its native ceiling.
sim.define("visual_effect", "lunatic/tfs:blast", {
    layers = {
        { kind = "flash", strength = 0.7, duration = 0.25 },
        { kind = "ring", strength = 1.5, duration = 0.4 },
        { kind = "sparks", strength = 14, duration = 0.5 },
        { kind = "shake", strength = 8, duration = 0.6 },
        { kind = "glow", strength = 2, range = 4, duration = 0.6 },
        { kind = "sprite", visual_layer = "effects", sprite = "blast_fire", duration = 1.0 },
    },
})

-- Windoor electronics arc until the bypass starts (tg windowdoor.dm:372-385).
sim.define("visual_effect", "lunatic/tfs:windoor_spark", {
    layers = {
        { kind = "sparks", strength = 6, duration = 0.6 },
    },
})

-- Electrical spark and brief glow (`content/lib/ignition.luau`;
-- tg effects_sparks.dm:8-13,20-21,44: light 1.5 / 2, lives 2 s).
sim.define("visual_effect", "lunatic/tfs:ignition", {
    layers = {
        { kind = "sparks", strength = 2, duration = 0.35 },
        { kind = "glow", strength = 2, range = 1.5, duration = 2.0 },
    },
})

-- Single jolt when a shut-in occupant busts out of a sealed closet
-- (`content/lib/closets/breakout.luau`; pack judgment, not tg's
-- `closets.dm:97,99,1129`).
sim.define("visual_effect", "lunatic/tfs:closet_breakout_shake", {
    layers = {
        { kind = "shake", strength = 4, duration = 0.5 },
    },
})

-- The crusher's contact (`content/structures/process/crusher.luau`): thrown
-- from the painted contact line at the cue, each in its pixel's own color.
sim.define("visual_effect", "lunatic/tfs:crusher_sparks", {
    layers = {
        {
            kind = "sparks",
            strength = 12,
            duration = 0.45,
            from = "sparks",
            emission = "burst",
            color = "paint",
        },
    },
})

-- A shuttle leaving or setting down, felt from the cabin panel outward
-- (`content/lib/shuttles/jolt.luau`). tg shakes for its 0.3 s knockdown.
sim.define("visual_effect", "lunatic/tfs:shuttle_jolt", {
    layers = {
        { kind = "shake", strength = 6, duration = 0.3 },
    },
})

-- The outline of a ship about to land (`content/lib/shuttles/warning.luau`),
-- centered on an 11 or 13 tile hull that reaches south from its gate.
sim.define("visual_effect", "lunatic/tfs:landing_marking_narrow", {
    layers = {
        { kind = "sprite", visual_layer = "fixture", sprite = "landing_marking_narrow", offset_y = 5, duration = 2 },
    },
})
sim.define("visual_effect", "lunatic/tfs:landing_marking_wide", {
    layers = {
        { kind = "sprite", visual_layer = "fixture", sprite = "landing_marking_wide", offset_y = 6, duration = 2 },
    },
})

-- Liquid landing from the level above (`content/lib/liquid_splash.luau`):
-- one turn of the four 100 ms frames, tinted like the puddle it lands in.
sim.define("visual_effect", "lunatic/tfs:liquid_splash", {
    layers = {
        { kind = "sprite", visual_layer = "effects", sprite = "liquid_splash_burst", duration = 0.4, fade = false },
    },
})
