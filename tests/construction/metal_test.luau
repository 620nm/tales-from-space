local composition = require("@helpers/composition")
local ui_controls = require("@helpers/ui_controls")

-- Metal sheets: the two-stage wall, and the sanity check that runs
-- twice. Scenario 1 walks the chain (girder, then wall). Scenario 2 is
-- the point of the second check: a build the tile cannot take is
-- refused BEFORE the do_after, so nobody spends four seconds on it.
t.world(
    [==[(
    name: "site",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(2, 1, "metal")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    7
)

local p = t.join()
t.tick()
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "metal"))) -- pick up the sheets
t.run_ticks(2)

ui_controls.build(p, "metal", "girder", 2, 2) -- raise a girder on the neighboring floor
t.run_seconds(4.5)
assert(t.ledger_has("StructureStep", "girder", "built"), "the girder rose")

t.click(p, 2, 2, assert(t.target_at(p, 2, 2))) -- plate the standing girder into a wall
t.run_seconds(4.5)
assert(composition.matches(2, 2, { "station_base", "floor_tiles", "wall" }), "the wall closed, got " .. composition.describe(2, 2))

-- Scenario 2: the precheck. You are standing on this tile, so no
-- girder can rise here — and the refusal comes at once, not after a
-- four-second do_after that quietly produces nothing.
local _ = t.messages(p)
t.click_tile(p, 1, 1)
t.run_ticks(2)
local said = t.messages(p)
local refused = false
for _, m in ipairs(said) do
    if m == "Something is in the way." then
        refused = true
    end
    assert(m ~= "You start assembling a girder.", "the work never started")
end
assert(refused, "the precheck said why")

-- Scenario 3: wall smooth tiling. Regular and reinforced walls smooth with
-- each other and into titanium walls, while titanium walls smooth nothing
-- back. Adding and removing a wall to the north resmooths the corner live.
t.world(
    [==[(
    name: "wall smoothing",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'R': (composition: (components: [(component: "station_base"), (component: "reinforced_wall")])),
        'T': (composition: (components: [(component: "station_base"), (component: "titanium_wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.#RT.#",
                "#.....#",
                "#######",
            ],
            structures: [
                (3, 1, "player_spawn", { "jobs": "medic" }),
                (1, 2, "player_spawn", { "jobs": "assistant" }),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

local north_viewer = t.join("medic")
local west_viewer = t.join("assistant")
t.tick()

local function has_comp_sprite(viewer: number, x: number, y: number, expected: string): boolean
    for _, row in t.seen_composition(viewer, x, y) do
        if row.kind == "component" and row.sprite == expected then
            return true
        end
    end
    return false
end

assert(has_comp_sprite(north_viewer, 2, 2, "wall-4"), "wall at (2, 2) joins east reinforced wall")
assert(has_comp_sprite(north_viewer, 3, 2, "reinforced_wall-12"), "reinforced wall at (3, 2) joins west and east")
assert(has_comp_sprite(north_viewer, 4, 2, "titanium_wall-0"), "titanium wall at (4, 2) ignores reinforced wall")

assert(t.set_composition(2, 1, "wall"), "place north wall")
t.tick()
assert(has_comp_sprite(west_viewer, 2, 2, "wall-5"), "wall at (2, 2) resmooths to NORTH|EAST")

assert(t.set_composition(2, 1, "floor"), "remove north wall")
t.tick()
assert(has_comp_sprite(west_viewer, 2, 2, "wall-4"), "wall at (2, 2) returns to EAST")
