-- The standing sea's 1.5 m depth meets a half-tile sand rim. Water spilled
-- above the sill runs into the sea while the far shore stays dry. The sea
-- returns to its ideal after the spill and slick, with normal air pressure
-- over the water (the engine's docs/matter-world/liquid-floors.md and ideal.md).
t.world(
    [==[(
    name: "sea shore",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: ()),
        'w': (composition: (substrate: Named("ground"), material: Named("sea_water"), components: [])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#aaawwww#",
                "#aaawwww#",
                "#aaawwww#",
                "#aaawwww#",
                "#aaawwww#",
                "#aaawwww#",
                "#aaawwww#",
                "#########",
            ],
            structures: [(6, 3, "player_spawn")],
            painted: [(3, 2, "spill"), (5, 5, "slick")],
            solid: [
                (1, 1, StepOf("half", Blend("sand_ground"))),
                (2, 1, StepOf("half", Blend("sand_ground"))),
                (3, 1, StepOf("half", Blend("sand_ground"))),
                (1, 2, StepOf("half", Blend("sand_ground"))),
                (2, 2, StepOf("half", Blend("sand_ground"))),
                (3, 2, StepOf("half", Blend("sand_ground"))),
                (1, 3, StepOf("half", Blend("sand_ground"))),
                (2, 3, StepOf("half", Blend("sand_ground"))),
                (3, 3, StepOf("half", Blend("sand_ground"))),
                (1, 4, StepOf("half", Blend("sand_ground"))),
                (2, 4, StepOf("half", Blend("sand_ground"))),
                (3, 4, StepOf("half", Blend("sand_ground"))),
                (1, 5, StepOf("half", Blend("sand_ground"))),
                (2, 5, StepOf("half", Blend("sand_ground"))),
                (3, 5, StepOf("half", Blend("sand_ground"))),
                (1, 6, StepOf("half", Blend("sand_ground"))),
                (2, 6, StepOf("half", Blend("sand_ground"))),
                (3, 6, StepOf("half", Blend("sand_ground"))),
                (1, 7, StepOf("half", Blend("sand_ground"))),
                (2, 7, StepOf("half", Blend("sand_ground"))),
                (3, 7, StepOf("half", Blend("sand_ground"))),
            ],
        ),
    ],
    roof: [
        "#########",
        "#aaaaaaa#",
        "#aaaaaaa#",
        "#aaaaaaa#",
        "#aaaaaaa#",
        "#aaaaaaa#",
        "#aaaaaaa#",
        "#aaaaaaa#",
        "#########",
    ],
    blends: {
        "spill": (rows: [("water", 1110.0)], temperature_k: 293.15, amount: total),
        "slick": (rows: [("ethanol", 342.0)], temperature_k: 293.15, amount: total),
    },
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local matter_look = require("@helpers/matter_look")

local SEA_L = 1500 -- content/terrain.luau's deep_liquid depth over a 1 m² tile
local ONE_ATMOSPHERE_KPA = 101.325
local WARNING_HIGH_PRESSURE_KPA = 325 -- tg: code/__DEFINES/atmospherics/atmos_core.dm

local function liters(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    return if liquid then liquid.water or 0 else 0
end

local p = t.join()
local health = t.health(p).health
t.run_ticks(4)

local initial_depth_l = liters(5, 3)
assert(math.abs(initial_depth_l - SEA_L) < 1, "a sea tile stands 1.5 m deep, got " .. initial_depth_l .. " L")
local open_water = matter_look.parts(p, 5, 3, "puddle")
assert(#open_water == 1 and open_water[1].rung == 6, "deep water draws a single open-water rung")

local spill_l = liters(3, 2)
assert(spill_l > 5, "the shore's spill starts above the film, got " .. spill_l .. " L")
local peak_l = liters(4, 2)
for _ = 1, 20 do
    t.run_seconds(1)
    peak_l = math.max(peak_l, liters(4, 2))
end
assert(peak_l > SEA_L + 0.5, "spill water reaches the sea across the sill, got " .. peak_l .. " L")
t.run_seconds(100)

local far_shore_l = liters(3, 7)
assert(far_shore_l < 1, "the shore far from the spill stays dry, got " .. far_shore_l .. " L")
local remaining_l = liters(3, 2)
assert(remaining_l < 5, "the spill ran in and left a film, got " .. remaining_l .. " L")

local kpa = assert(t.room_pressure(6, 3))
assert(
    math.abs(kpa - ONE_ATMOSPHERE_KPA) < 0.1 * ONE_ATMOSPHERE_KPA,
    "the air over a deep tile stands at the sky's pressure, not squeezed, got " .. kpa
)
assert(kpa < WARNING_HIGH_PRESSURE_KPA, "the body's own tile reads under the warning band, got " .. kpa)
assert(t.health(p).health == health, "and takes no pressure effect")

local function ethanol(): number
    local total = 0
    for x = 4, 7 do
        for y = 1, 7 do
            local liquid = t.room_liquid(x, y)
            total += if liquid then liquid.ethanol or 0 else 0
        end
    end
    return total
end

assert(ethanol() > 1, "the slick is still on the sea, got " .. ethanol() .. " L")
t.run_seconds(960)
assert(ethanol() < 0.1, "and washes out, got " .. ethanol() .. " L")
for y = 1, 7 do
    local settled_l = liters(4, y)
    assert(math.abs(settled_l - SEA_L) < 1, "the sea exports the spill and returns to its ideal, got " .. settled_l .. " L")
end
