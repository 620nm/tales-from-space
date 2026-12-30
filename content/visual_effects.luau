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
-- laid on the middle of an 11 or 13 tile hull.
-- The name ends in the way the bow points, unless that is north.
for _, mark in { { name = "narrow", middle = 5, half = 3 }, { name = "wide", middle = 6, half = 4 } } do
    for _, side in {
        { name = "", rotation = 0 },
        { name = "_east", rotation = 90 },
        { name = "_south", rotation = 180 },
        { name = "_west", rotation = 270 },
    } do
        -- The hull's own tiles: whoever sees one of them sees the marks there.
        local across, along = mark.half, mark.middle
        if side.rotation % 180 ~= 0 then
            across, along = along, across
        end
        local area = { x = -across, y = -along, width = 2 * across + 1, height = 2 * along + 1 }
        sim.define("visual_effect", "lunatic/tfs:landing_marking_" .. mark.name .. side.name, {
            area = area,
            layers = {
                {
                    kind = "sprite",
                    visual_layer = "fixture",
                    sprite = "landing_marking_" .. mark.name,
                    rotation = side.rotation,
                    duration = 2,
                },
            },
        })
        -- Upright whichever way the outline is turned, and over the ship as it
        -- comes down.
        sim.define("visual_effect", "lunatic/tfs:landing_countdown_" .. mark.name .. side.name, {
            area = area,
            layers = {
                {
                    kind = "text",
                    visual_layer = "fixture",
                    message = "lunatic/tfs:lib.shuttle.landing_countdown",
                    color = "#FFD23C",
                    edge = "#1A1210",
                    scale = 4,
                    overhead = true,
                    step = 0.1,
                    decimals = 1,
                },
            },
        })
    end
end

-- Liquid landing from the level above (`content/lib/liquid_splash.luau`):
-- one turn of the four 100 ms frames, tinted like the puddle it lands in.
sim.define("visual_effect", "lunatic/tfs:liquid_splash", {
    layers = {
        { kind = "sprite", visual_layer = "effects", sprite = "liquid_splash_burst", duration = 0.4, fade = false },
    },
})

-- Gravity battery quench warning (`content/lib/power/grav_quench.luau`):
-- cryogenic glow, venting vapor plume, and housing shudder.
sim.define("visual_effect", "lunatic/tfs:grav_quench_warning", {
    layers = {
        { kind = "flicker_glow", strength = 2.5, range = 6, color = "#66D8FF", duration = 2.5 },
        { kind = "plume", strength = 0.85, speed = 48, color = "#DCE8F2", duration = 2.5 },
        { kind = "shake", strength = 4, duration = 1.0 },
    },
})

-- Gravity battery cryogenic rupture and magnetic collapse flash
-- (`content/lib/power/grav_quench.luau`).
sim.define("visual_effect", "lunatic/tfs:grav_quench_flash", {
    layers = {
        { kind = "flash", strength = 0.9, color = "#C8F0FF", duration = 0.35 },
        { kind = "ring", strength = 6.0, color = "#88E0FF", duration = 0.6 },
        { kind = "sparks", strength = 32, speed = 192, color = "#88E0FF", duration = 0.7 },
        { kind = "shake", strength = 16, duration = 0.8 },
        { kind = "glow", strength = 4, range = 12, color = "#A8ECFF", duration = 1.0 },
    },
})

-- High-voltage lightning arcs (`content/lib/tesla_arc.luau`): three base-range
-- buckets keep jagged amplitude proportional when scaled across 0.5..=8.0 tiles.
sim.define("visual_effect", "lunatic/tfs:tesla_arc_short", {
    layers = {
        { kind = "arc", strength = 6, range = 1.5, color = "#9CEEFF", duration = 0.35 },
    },
})

sim.define("visual_effect", "lunatic/tfs:tesla_arc_mid", {
    layers = {
        { kind = "arc", strength = 10, range = 3.5, color = "#9CEEFF", duration = 0.35 },
    },
})

sim.define("visual_effect", "lunatic/tfs:tesla_arc_long", {
    layers = {
        { kind = "arc", strength = 14, range = 6.5, color = "#9CEEFF", duration = 0.4 },
    },
})

-- Localized electrical impact burst (`content/lib/tesla_arc.luau`).
sim.define("visual_effect", "lunatic/tfs:tesla_hit", {
    layers = {
        { kind = "sparks", strength = 12, speed = 128, color = "#9CEEFF", duration = 0.35 },
        { kind = "glow", strength = 2.0, range = 3, color = "#88E0FF", duration = 0.45 },
        { kind = "shake", strength = 3, duration = 0.25 },
    },
})

-- Body electrocution spark burst (`content/lib/electrocution.luau`).
sim.define("visual_effect", "lunatic/tfs:electrocute_spark", {
    layers = {
        { kind = "sparks", strength = 8, speed = 96, color = "#A8ECFF", duration = 0.35 },
        { kind = "glow", strength = 1.5, range = 2, color = "#88E0FF", duration = 0.35 },
    },
})

-- Grounding rod arc absorption flash (`content/fixtures/power/grounding_rod.luau`).
sim.define("visual_effect", "lunatic/tfs:grounding_rod_hit", {
    layers = {
        { kind = "sprite", visual_layer = "fixture", sprite = "grounding_rod_hit", duration = 0.5, fade = false },
        { kind = "sparks", strength = 10, speed = 96, color = "#88E0FF", duration = 0.4 },
        { kind = "glow", strength = 2.5, range = 4, color = "#88E0FF", duration = 0.5 },
    },
})
