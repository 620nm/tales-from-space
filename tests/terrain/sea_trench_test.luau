-- A trench below the sea fills and holds water while the sea replenishes
-- its supply (the engine's docs/matter-world/ideal.md).
--
-- The sea stands at level 0. Water can fall through the open columns at
-- (4, 2) and (5, 2) into the cut on level -1. The sand step rims the cut.
t.world(
    [==[(
    name: "sea trench",
    needs: ["gravity"],
    levels_below_ground: 1,
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        'o': (outdoors: true, composition: ()),
        'w': (outdoors: true, composition: (substrate: Named("ground"), material: Named("sea_water"), components: [])),
    },
    ground: (
        legend: {
            'd': (height: -1),
            '#': (height: 1, material: Some(Blend("sand_ground"))),
        },
        rows: [
            "########",
            "#...##.#",
            "#...dd.#",
            "#...##.#",
            "########",
        ],
    ),
    levels: [
        (
            rows: [
                "oooooooo",
                "oooooooo",
                "oooooooo",
                "oooooooo",
                "oooooooo",
            ],
        ),
        (
            rows: [
                "oooooooo",
                "owwwoooo",
                "owwwoooo",
                "owwwoooo",
                "oooooooo",
            ],
            solid: [(6, 2, StepOf("half", Blend("sand_ground")))],
            structures: [(6, 1, "player_spawn")],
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

local function stored_liters(): number
    local total = liters(4, 2, -1) + liters(5, 2, -1)
    for x = 1, 3 do
        for y = 1, 3 do
            total += liters(x, y, 0)
        end
    end
    return total
end

local dry = liters(5, 2, -1)
assert(dry < 1, "the trench starts dry, got " .. dry .. " L")
local initial = stored_liters()

t.join()
t.run_seconds(600)
local filled = liters(5, 2, -1)
local sea = liters(1, 2, 0)
local land = liters(6, 2, 0)
assert(filled > 1850, "the far end of the cut fills, got " .. filled .. " L")
assert(sea > 1350, "the sea stays near full while it feeds the cut, got " .. sea .. " L")
assert(land < 1, "the sand rim stays dry, got " .. land .. " L")
local gained = stored_liters() - initial
assert(gained > filled, "the ideal supplies over one cut cell of additional water, got " .. gained .. " L")

t.run_seconds(60)
local held = liters(5, 2, -1)
assert(held > filled - 1, "the trench holds its water, from " .. filled .. " to " .. held .. " L")
