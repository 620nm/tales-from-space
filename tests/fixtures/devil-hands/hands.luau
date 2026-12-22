-- A devil draws what each hand holds, and wounded to death it drops both items,
-- wears its death picture, stops, and is gone when the picture ends.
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

    -- Each step wounds it by 40 (the fixture mode).
    local function wound(count: number): ()
        for step = 1, count do
            t.move(rider, if step % 2 == 1 then "east" else "west")
            t.run_seconds(1)
        end
    end
    local wounds = assert(t.body(rider)).max_health // 40
    wound(wounds - 1)
    local wounded = assert(t.body(rider))
    assert(wounded.health > 0 and wounded.controllable, "all but the last wound leave it up")
    assert(held_pictures(rider).held_wrench_l, "and still holding the wrench")

    t.move(rider, if wounds % 2 == 1 then "east" else "west")
    for _ = 1, t.tick_hz() do
        t.tick()
        if assert(t.body(rider)).health <= 0 then
            break
        end
    end
    t.tick()
    local dead = assert(t.body(rider))
    assert(dead.health <= 0, ("%s is left %g health"):format(sprite, dead.health))
    assert(#t.script_errors() == 0, "dying raises nothing")
    assert(not dead.animate and not dead.controllable and not dead.grasping, "it is dead")
    assert(dead.label == "Dead", "and is told so")
    local seen = t.seen(rider)
    assert(seen.layers[1].sprite == sprite .. "_death", "it wears its death picture")
    -- The picture is baked for the turn a lying body is given.
    assert(seen.posture == "lying", "and lies down in it")
    local x, y = t.pos(rider)
    local dropped = t.items_at(x, y)
    assert(table.find(dropped, "wrench") and table.find(dropped, "crowbar"), "both items lie on its tile")
    local hands = t.hands(rider)
    assert(not hands[1] and not hands[2], "and its hands are empty")
    assert(t.rig_point(t.body_id(rider), "hand_l") == nil, "the death picture paints no left fist")
    assert(next(held_pictures(rider)) == nil, "so nothing held is drawn")

    t.move(rider, "east")
    t.run_seconds(0.5)
    local still_x, still_y = t.pos(rider)
    assert(still_x == x and still_y == y, "a dead devil takes no step")

    t.run_seconds(0.5)
    assert(#t.bodies_at(x, y) == 0, "the body goes when its death picture ends")
    assert(not pcall(t.body, rider), "and leaves its player without one")
    dropped = t.items_at(x, y)
    assert(table.find(dropped, "wrench") and table.find(dropped, "crowbar"), "both items stay behind")
    assert(#t.script_errors() == 0, "no handler raised")
end
