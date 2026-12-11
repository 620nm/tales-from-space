-- Water in a finite basin drains into an adjoining cut. An enclosed
-- shallow lake loses water as steam under a hotter sun.
--
-- At level -1, three filled columns share their water with one dry cut.
-- At level 0, raised ground encloses a separate meter-deep lake.
t.world(
    [==[(
    name: "lake",
    needs: ["gravity"],
    levels_below_ground: 1,
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        'o': (outdoors: true, composition: ()),
        'l': (outdoors: true, composition: (substrate: Named("ground"), material: Named("lake_water"), components: [])),
    },
    ground: (
        legend: {
            'l': (liquid: Some("lake_water")),
            'd': (height: -1),
            's': (material: Some(Blend("sand_ground"))),
            '#': (height: 1, material: Some(Blend("sand_ground"))),
        },
        rows: [
            "lllds#####",
            "lllds#...#",
            "lllds#...#",
            "lllds#...#",
            "lllds#####",
        ],
    ),
    levels: [
        (
            rows: [
                "oooooooooo",
                "oooooooooo",
                "oooooooooo",
                "oooooooooo",
                "oooooooooo",
            ],
        ),
        (
            rows: [
                "oooooooooo",
                "oooooolllo",
                "oooooolllo",
                "oooooolllo",
                "oooooooooo",
            ],
            structures: [(4, 2, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local function liters(x: number, y: number, level: number): number
    local liquid = assert(t.room_liquid(x, y, level), "expected a room at the measured tile")
    return liquid.water or 0
end

local full_liters = assert(t.tile()).cell_volume_m3 * 1000
local initial = liters(0, 2, -1)
assert(math.abs(initial - full_liters) < 1, "the carved lake fills to its rim, got " .. initial .. " L")
assert(liters(3, 2, -1) < 1, "the cut starts dry")
local shallow = liters(7, 2, 0)
assert(math.abs(shallow - 1000) < 1, "the enclosed lake starts a meter deep, got " .. shallow .. " L")

t.join()
t.run_seconds(240)
local drained = liters(0, 2, -1)
local in_cut = liters(3, 2, -1)
-- Three full columns and one dry column level out at about 75% full.
assert(drained > 0.7 * full_liters and drained < 0.8 * full_liters, "the finite lake drains, got " .. drained .. " L")
assert(math.abs(in_cut - drained) < 5, "the cut levels with the lake, got " .. in_cut .. " L")
assert(liters(4, 2, 0) < 5, "the land above the cut stays dry")

-- The enclosed lake has no outlet. The sun brings it to a boil.
local before = liters(7, 2, 0)
t.set_environment({ sink_k = 293.15, insolation = 5e8 })
t.run_seconds(600)
local lake_k = assert(t.room_temperature(7, 2, 0))
local after = liters(7, 2, 0)
assert(lake_k > 373, "the sun brings the lake to the boil, got " .. lake_k .. " K, " .. after .. " L")
assert(after < before - 10, "and a heated lake boils away, from " .. before .. " to " .. after .. " at " .. lake_k .. " K")
local steam = t.room_gas(7, 2, 0)
assert(steam and (steam.water or 0) > 0, "into steam over it")
