-- The copied spec pack's fixture harness changes this human's crossing at a
-- player-driven boundary.
-- The same body hits a table while grounded, crosses it while hovering, then
-- returns to the walk row and is blocked by that table again.
t.set_round_flag("lunatic/tfs:breathing", false)
t.world(
    [==[(
    name: "hover harness crossing",
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "#......#",
                "########",
            ],
            structures: [(2, 2, "player_spawn"), (3, 2, "table")],
            items: [(2, 3, "hover_harness")],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    0
)

local p = t.join()
t.run_ticks(4)
t.click(p, 2, 3, assert(t.target_at(p, 2, 3, "hover_harness")))
t.run_ticks(2)
assert(t.hands(p).held == "hover_harness", "the player picks up the hover harness")

local function assert_x(expected: number, reason: string)
    local x, y = t.pos(p)
    assert(y == 2 and x == expected, ("%s: expected x=%d, got (%d, %d)"):format(reason, expected, x, y))
end

t.move(p, "east")
t.run_ticks(4)
assert_x(2, "the walking body cannot cross the table")

t.use_self(p)
t.run_ticks(2)
t.move(p, "east")
t.run_ticks(4)
assert_x(3, "the hovering body crosses the same table")

t.use_self(p)
t.run_ticks(2)
t.move(p, "west")
t.run_ticks(4)
assert_x(2, "the harness returns the same body to the walk row")
t.move(p, "east")
t.run_ticks(4)
assert_x(2, "the reset walking body is blocked by the table again")
