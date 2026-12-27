-- Each service gets a map for its ship to fly on. Three consoles alone are
-- enough to ask for them, and all three maps are ready well before the first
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

-- The flight maps that were ready by now, by the letter of their service.
local function ready(): { [string]: { tick: number, seconds: number } }
    local found = {}
    for _, row in t.ledger_rows("lunatic/tfs:ship_map_ready") :: any do
        local letter = string.match(row.fields.logical, "^lunatic/tfs:ship_(%l)$")
        found[assert(letter, `a flight map named {row.fields.logical}`)] = { tick = row.tick, seconds = assert(tonumber(row.fields.seconds)) }
    end
    return found
end

for _, kind in { "terrestrial", "space" } do
    t.world(string.format(HOST, kind), 0, "free_build")
    t.run_seconds(timings.FIRST_DEPARTURE_SECONDS.a - timings.IGNITION_SECONDS)
    local maps = ready()
    for _, letter in { "a", "b", "c" } do
        local map = assert(maps[letter], `{kind}: a map for {letter} before the doors of A shut`)
        assert(map.seconds < 1, `{kind}: {letter} waited {map.seconds} s for its map`)
    end
    assert(#t.script_errors() == 0)
end

-- Losing the first install response holds the other two requests until the
-- ten-second timeout. The first ship already has a map and needs no second one.
t.world(string.format(HOST, "space"), 0, "free_build")
t.fail_next_handler("maps.instantiate.done")
t.run_seconds(9)
local errors = t.script_errors()
assert(#errors == 1 and string.find(errors[1].why, "failed by the spec", 1, true))
assert(#t.ledger_rows("lunatic/tfs:ship_map_ready") == 0, "no competing install during the wait")
t.run_seconds(3)
local recovered = t.ledger_rows("lunatic/tfs:ship_map_ready") :: any
assert(#recovered == 2, "both waiting services resume")
assert(recovered[1].fields.logical ~= recovered[2].fields.logical, "no duplicate install")
assert(#t.script_errors() == 0)

-- In the shuttle yard, with its ships in place, no ship waits for its map.
t.world_file("shuttle_yard.ron", 0, "free_build")
t.join()
for _ = 1, 2 * timings.FIRST_DEPARTURE_SECONDS.a * t.tick_hz() do
    if #t.ledger_rows("region_moved") > 0 then
        break
    end
    t.run_ticks(1)
end
local left = assert(t.ledger_rows("region_moved")[1], "the courier left") :: any
local maps = ready()
for _, letter in { "a", "b" } do
    local map = assert(maps[letter], `the yard: a map for {letter}`)
    assert(map.tick < left.tick, `the map for {letter} was ready at {map.tick}, the first ship left at {left.tick}`)
end
assert(math.abs(left.tick / t.tick_hz() - timings.FIRST_DEPARTURE_SECONDS.a) < 1, `it left on time: {left.tick}`)
