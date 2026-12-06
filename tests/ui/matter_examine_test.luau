local composition = require("@helpers/composition")

type MatterCase = {
    name: string,
    x: number,
    y: number,
    warmth: string?,
}

local function index_of(look: SpecExamine, text: string): number?
    for i, line in ipairs(look.lines) do
        if line:find(text, 1, true) ~= nil then
            return i
        end
    end
    return nil
end

local function assert_warmth_after_contents(look: SpecExamine, warmth: string, name: string)
    local contents = index_of(look, "solid salt")
    local thermal = index_of(look, warmth)
    assert(contents ~= nil, name .. " shows its contents row")
    assert(thermal ~= nil, name .. " shows " .. warmth)
    assert(contents < thermal, name .. " places warmth after the visible contents")
end

local function assert_silent(look: SpecExamine, name: string)
    for _, warmth in ipairs({
        "It is cold to the touch.",
        "It is warm.",
        "It is hot.",
        "It is scalding.",
    }) do
        assert(index_of(look, warmth) == nil, name .. " stays silent: " .. warmth)
    end
end

-- With 1/64 mol of salt, its 50.5 J/mol/K heat capacity yields exact band boundaries.
t.world(
    [==[(
    name: "matter examine",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "cold": (rows: [("salt:solid", 0.015625)], temperature_k: 270.0, amount: total),
        "silence_floor": (rows: [("salt:solid", 0.015625)], temperature_k: 280.0, amount: total),
        "silence_ceiling": (rows: [("salt:solid", 0.015625)], temperature_k: 315.0, amount: total),
        "warm_floor": (rows: [("salt:solid", 0.015625)], temperature_k: 316.0, amount: total),
        "warm_ceiling": (rows: [("salt:solid", 0.015625)], temperature_k: 370.0, amount: total),
        "hot_floor": (rows: [("salt:solid", 0.015625)], temperature_k: 371.0, amount: total),
        "hot_ceiling": (rows: [("salt:solid", 0.015625)], temperature_k: 500.0, amount: total),
        "scalding": (rows: [("salt:solid", 0.015625)], temperature_k: 520.0, amount: total),
        "minimum": (rows: [("salt:solid", 0.005)], temperature_k: 340.0, amount: total),
        "trace": (rows: [("salt:solid", 0.0049)], temperature_k: 520.0, amount: total),
        "fixture": (rows: [("salt:solid", 0.01)], temperature_k: 340.0, amount: total),
        "warm_puddle": (rows: [("water", 55.51), ("lube:liquid", 0.005)], temperature_k: 340.0, amount: total),
        "trace_puddle": (rows: [("water", 55.51), ("lube:liquid", 0.0049)], temperature_k: 340.0, amount: total),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [(3, 3, "player_spawn")],
            machines: [(3, 4, "chem_heater")],
            items: [
                (1, 1, "beaker", { "blend": "cold" }),
                (2, 1, "beaker", { "blend": "silence_floor" }),
                (3, 1, "beaker", { "blend": "silence_ceiling" }),
                (4, 1, "beaker", { "blend": "warm_floor" }),
                (5, 1, "beaker", { "blend": "warm_ceiling" }),
                (1, 2, "beaker", { "blend": "hot_floor" }),
                (2, 2, "beaker", { "blend": "hot_ceiling" }),
                (3, 2, "beaker", { "blend": "scalding" }),
                (4, 2, "beaker", { "blend": "minimum" }),
                (5, 2, "beaker", { "blend": "trace" }),
                (4, 3, "beaker", { "blend": "fixture" }),
                (5, 4, "beaker"),
            ],
            painted: [(1, 4, "warm_puddle"), (4, 5, "trace_puddle")],
        ),
    ],
)]==],
    0
)

local p = t.join()
t.tick()

local puddle = assert(composition.examine_deck(p, 1, 4), "the visible puddle floor answers examine")
assert(puddle.title == "floor", "the puddle remains on the floor: " .. puddle.title)
local floor_lines = table.concat(puddle.lines, " | ")
assert(index_of(puddle, "55.51 mol of liquid water") ~= nil, "the visible puddle names its water amount: " .. floor_lines)
assert(index_of(puddle, "0.01 mol of liquid lube") ~= nil, "the puddle keeps its exact 0.005 mol row: " .. floor_lines)
assert_silent(puddle, "visible puddle")

local trace_floor = assert(composition.examine_deck(p, 4, 5), "the floor with trace lube answers examine")
assert(index_of(trace_floor, "55.51 mol of liquid water") ~= nil, "the carrier remains visible")
assert(index_of(trace_floor, "liquid lube") == nil, "a puddle hides its 0.0049 mol row")
assert_silent(trace_floor, "puddle with a hidden row")

local cases: { MatterCase } = {
    { name = "cold", x = 1, y = 1, warmth = "It is cold to the touch." },
    { name = "280 K floor", x = 2, y = 1, warmth = nil },
    { name = "315 K ceiling", x = 3, y = 1, warmth = nil },
    { name = "warm lower side", x = 4, y = 1, warmth = "It is warm." },
    { name = "370 K ceiling", x = 5, y = 1, warmth = "It is warm." },
    { name = "hot lower side", x = 1, y = 2, warmth = "It is hot." },
    { name = "500 K ceiling", x = 2, y = 2, warmth = "It is hot." },
    { name = "scalding", x = 3, y = 2, warmth = "It is scalding." },
    { name = "exact display minimum", x = 4, y = 2, warmth = "It is warm." },
}

for _, case in ipairs(cases) do
    local target = assert(t.target_at(p, case.x, case.y, "beaker"), case.name .. " is visible")
    local look = assert(t.examine(p, case.x, case.y, target), case.name .. " answers examine")
    if case.warmth == nil then
        assert(index_of(look, "solid salt") ~= nil, case.name .. " still has visible contents")
        assert_silent(look, case.name)
    else
        assert_warmth_after_contents(look, case.warmth, case.name)
    end
end

local trace = assert(t.target_at(p, 5, 2, "beaker"), "the trace beaker is visible")
local trace_look = assert(t.examine(p, 5, 2, trace), "the trace beaker answers examine")
assert(index_of(trace_look, "solid salt") == nil, "trace matter has no displayed row")
assert_silent(trace_look, "trace-only vessel")

local empty = assert(t.target_at(p, 5, 4, "beaker"), "the empty beaker is visible")
local empty_look = assert(t.examine(p, 5, 4, empty), "the empty beaker answers examine")
assert(index_of(empty_look, "It is empty.") ~= nil, "the empty vessel says it is empty")
assert_silent(empty_look, "empty vessel")

local fixture_item = assert(t.target_at(p, 4, 3, "beaker"), "the warm vessel is visible")
t.click(p, 4, 3, fixture_item)
t.tick()
assert(t.hands(p).held == "beaker", "the examined vessel is in the active hand")
assert_warmth_after_contents(
    assert(t.examine_held(p), "the held vessel answers"),
    "It is warm.",
    "held vessel"
)
local heater = assert(t.target_at(p, 3, 4), "the heater is visible")
t.click(p, 3, 4, heater)
t.tick()
assert(t.hands(p).held == nil, "the heater accepts the vessel")
local fixture_look = assert(t.examine(p, 3, 4, heater), "the fixture answers examine")
assert_warmth_after_contents(fixture_look, "It is warm.", "docked vessel")
assert(index_of(fixture_look, "A vessel is docked in it.") ~= nil, "the fixture names its docked vessel")
