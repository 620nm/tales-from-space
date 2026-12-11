-- A look at a carved sea names the basalt beneath it and reports water filling
-- its bed. A look at wet plating reports a puddle on the deck, which hides
-- the underlying sand (the engine's docs/wiki/examine.md).
t.world(
    [==[(
    name: "ground examine",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        'o': (outdoors: true, composition: ()),
        'p': (outdoors: true, composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    ground: (
        legend: {
            'a': (material: Some(Blend("sand_ground"))),
            'w': (material: Some(Blend("basalt_ground")), liquid: Some("sea_water")),
        },
        rows: ["aaaawwww", "aaaawwww", "aaaawwww"],
    ),
    levels_below_ground: 1,
    levels: [
        (rows: ["oooooooo", "oooooooo", "oooooooo"]),
        (
            rows: ["oooooooo", "oooooooo", "ppoooooo"],
            structures: [(1, 1, "player_spawn")],
            painted: [(0, 2, "puddle")],
        ),
    ],
    blends: {
        "puddle": (rows: [("water", 55.51)], temperature_k: 293.15, amount: total),
    },
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local p = t.join()
t.run_ticks(4)

local function lines_at(x: number, y: number): { string }
    local seen = t.examine(p, x, y)
    assert(seen ~= nil, ("(%d,%d) answers a look"):format(x, y))
    return seen.lines
end

local function line_starting(lines: { string }, prefix: string): string?
    for _, line in lines do
        if string.sub(line, 1, #prefix) == prefix then
            return line
        end
    end
    return nil
end

local shore = lines_at(2, 1)
assert(table.find(shore, "The ground is sand.") ~= nil, "the shore names its ground: " .. table.concat(shore, " | "))
assert(line_starting(shore, "Filling the ground") == nil and line_starting(shore, "A puddle") == nil, "the sand is dry")

local plated = lines_at(0, 2)
local puddle = assert(
    line_starting(plated, "A puddle: "),
    "the wet deck reports its puddle: " .. table.concat(plated, " | ")
)
assert(string.find(puddle, "of liquid water.", 1, true), "the puddle names its water: " .. puddle)
assert(line_starting(plated, "Filling the ground") == nil, "the deck puddle does not fill a bed")
assert(line_starting(plated, "The ground is") == nil, "plating hides the sand: " .. table.concat(plated, " | "))

for _ = 1, 2 do
    t.move(p, "east")
    t.run_seconds(0.5)
end
t.move(p, "east")
t.run_seconds(3)
local falls = t.ledger_rows("level_changed")
assert(#falls == 1 and falls[1].via == "fall" and falls[1].levels == 1, "the viewer reaches the carved level")

local sea = lines_at(5, 1)
assert(table.find(sea, "The ground is bare basalt.") ~= nil, "the seabed names its rock: " .. table.concat(sea, " | "))
local bed = assert(line_starting(sea, "Filling the ground here: "), "the sea fills its bed: " .. table.concat(sea, " | "))
assert(string.find(bed, "of liquid water.", 1, true), "the sea names its water: " .. bed)
assert(line_starting(sea, "A puddle") == nil, "the carved sea reports one body of water: " .. table.concat(sea, " | "))
