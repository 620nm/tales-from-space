-- The welder's deconstruction ladder, scenario 1: sealing a hull
-- breach is a guarded do_after, attributed to the player who held the
-- torch. Since the construction interpreter landed, the torch has no
-- handler at all -- vacuum's own file says a welder closes it. (Port of the Rust m5 seal test; the
-- repressurization tail stays native until t grows a pressure query.)
t.world(
    [==[(
    name: "weld",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "############",
                "#..........#",
                "#..........#",
                "#..........#",
                "############",
            ],
            structures: [(2, 1, "player_spawn")],
            items: [(2, 2, "welder")],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
        "............",
    ],
)]==],
    7
)

local p = t.join()
t.tick()
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "welder"))) -- grab the welder underfoot-adjacent
t.use_self(p)
t.run_ticks(2)
assert(t.set_composition(1, 1, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(2.0) -- a couple of atmos ticks of venting
assert(t.is_breached(1, 1), "the breach opened the corner")

t.click_tile(p, 1, 1) -- start the weld (a 4 s do_after)
t.run_seconds(4.5)
assert(not t.is_breached(1, 1), "welded shut")
assert(t.ledger_has("DoAfterStarted", "space"), "the work starting is on the record")
assert(
    t.ledger_has("TurfChanged", "station_base", "Player"),
    "the seal is attributed to the player who held the torch"
)
assert(
    t.ledger_has("StructureStep", "space", "add_component:station_base"),
    "and the step names what the vacuum became"
)

-- Scenario 2: dropping the welder mid-weld trips the guard.
t.world(
    [==[(
    name: "interrupt",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(2, 1, "player_spawn")],
            items: [(3, 1, "welder")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

p = t.join()
t.tick()
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "welder"))) -- grab the welder
t.use_self(p)
t.run_ticks(2)
assert(t.set_composition(1, 1, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(0.5)
t.click_tile(p, 1, 1) -- start the weld
t.run_seconds(0.5)
t.drop(p) -- drop the torch mid-count
t.run_seconds(4.5)
assert(t.is_breached(1, 1), "no welder, no seal")
assert(t.ledger_has("DoAfterInterrupted"), "the guard caught the drop")
