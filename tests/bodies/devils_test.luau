-- The two devils stand on a map in their own pictures, with a hand point in
-- each fist where the art paints it. What they hold there is proved in the
-- copied pack of `tests/fixtures/devil-hands`, whose players ride them.
t.world(
    [==[(
    name: "devil room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [(1, 1, "player_spawn")],
            mobs: [(2, 1, "devil"), (4, 1, "arch_devil")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==],
    0
)
local viewer = t.join()
t.run_ticks(2)

type Fist = { point: string, x: number, y: number }

-- Pixels from the tile's center to the painted pixel's, +y down, facing south
-- (`assets/originals/art/mobs/devil_hands.lua`).
local function check(sprite: string, tile_x: number, fists: { Fist })
    local bodies = t.bodies_at(tile_x, 1)
    assert(#bodies == 1, sprite .. " stands on its tile")
    local id = bodies[1].id
    local seen = t.seen(viewer, id)
    assert(seen.facing == "south", sprite .. " faces " .. seen.facing)
    assert(#seen.layers == 1 and seen.layers[1].sprite == sprite, sprite .. " is one picture")
    for _, fist in fists do
        local point = assert(t.rig_point(id, fist.point), sprite .. " has no " .. fist.point)
        assert(
            point.offset_x * 32 == fist.x and point.offset_y * 32 == fist.y,
            ("%s %s is at (%g, %g)"):format(sprite, fist.point, point.offset_x * 32, point.offset_y * 32)
        )
    end
end

check("devil", 2, {
    { point = "hand_l", x = 8.5, y = 1.5 },
    { point = "hand_r", x = -9.5, y = 1.5 },
})
check("arch_devil", 4, {
    { point = "hand_l", x = 16.5, y = -2.5 },
    { point = "hand_r", x = -17.5, y = -2.5 },
})
assert(#t.script_errors() == 0, "no handler raised")
