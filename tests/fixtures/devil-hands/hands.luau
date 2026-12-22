-- A devil draws what each hand holds while its picture paints that fist, and
-- not while it does not. A human's held pictures sit at a fixed place whatever
-- the body wears, so the second half is what shows they hang on the points.
-- The spec client reports a layer's sprite, not the point it hangs on.
local ROOM =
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
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==]

local function held_pictures(player: number): { [string]: boolean }
    local held: { [string]: boolean } = {}
    for _, layer in t.seen(player).layers do
        if layer.sprite:sub(1, 5) == "held_" then
            assert(#layer.behind_in == 0, layer.sprite .. " is ordered by its point alone")
            held[layer.sprite] = true
        end
    end
    return held
end

for _, sprite in { "devil", "arch_devil" } do
    t.world(ROOM, 0, "fixture_" .. sprite)
    local rider = t.join()
    t.run_ticks(2)
    assert(assert(t.body(rider)).plan == sprite .. "_body", "the player rides the " .. sprite)

    t.give(rider, "wrench", 1)
    t.give(rider, "crowbar", 2)
    t.run_ticks(2)
    local held = held_pictures(rider)
    assert(held.held_wrench_l, sprite .. " shows the wrench in its left fist")
    assert(held.held_crowbar_r, sprite .. " shows the crowbar in its right fist")

    t.move(rider, "east")
    t.run_seconds(1)
    assert(t.seen(rider).layers[1].sprite == sprite .. "_death", "the step chose the handless picture")
    assert(t.rig_point(t.body_id(rider), "hand_l") == nil, "it paints no left fist")
    assert(next(held_pictures(rider)) == nil, "so nothing held is drawn")
    local hands = t.hands(rider)
    assert(hands[1] == "wrench" and hands[2] == "crowbar", "both items are still held")
    assert(#t.script_errors() == 0, "no handler raised")
end
