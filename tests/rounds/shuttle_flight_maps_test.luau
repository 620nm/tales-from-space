-- Each service gets a map for its ship to fly on. Three consoles alone are
-- enough to ask for them, and all three maps are there well before the first
-- scheduled departure, over a world that names a sky of its own and in space.
local timings = t.content_module("shuttles/timings") :: any
local HOST = [==[(
    name: "Three services",
    environment: (kind: Exact(%s)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [(
        rows: ["#######", "#.....#", "#.....#", "#######"],
        structures: [
            (1, 1, "player_spawn"),
            (2, 2, "berth_console", "apron_a"),
            (3, 2, "berth_console", "apron_b"),
            (4, 2, "berth_console", "apron_c"),
        ],
    )],
    roof: [".......", ".......", ".......", "......."],
)]==]

for _, kind in { "terrestrial", "space" } do
    t.world(string.format(HOST, kind), 0, "free_build")
    t.run_seconds(timings.FIRST_DEPARTURE_SECONDS.a - timings.IGNITION_SECONDS)
    local ready: { [string]: boolean } = {}
    for _, row in t.ledger_rows("map_instance_installing") :: any do
        ready[tostring(row.binding.logical_map_id)] = true
    end
    for _, letter in { "a", "b", "c" } do
        assert(ready["lunatic/tfs:ship_" .. letter], `{kind}: a map for {letter}`)
    end
    assert(#t.script_errors() == 0)
end
