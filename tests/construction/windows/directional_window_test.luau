-- One-sided directional windows (`shape = "face"`): edge-only blocking of
-- movement and gas with clear sight, multi-edge coexistence alongside windoors,
-- edge-aimed sheet construction with rival refusal, plain/lead two-step
-- disassembly, and reinforced/reinforced-lead five-tool disassembly.
local atmos_cell = require("@helpers/atmos_cell")
local ui_controls = require("@helpers/ui_controls")

local function sprite_of(p: number, x: number, y: number, id: string): string
    local target = assert(t.target_at(p, x, y, id), "expected " .. id .. " at " .. x .. "," .. y)
    local layer = assert(t.seen(p, target).layers[1], "expected visible layer for " .. id)
    return layer.sprite
end

local function step_to(p: number, dir: "north" | "south" | "east" | "west", expect_x: number, expect_y: number, why: string): ()
    t.move(p, dir)
    t.run_ticks(5)
    local x, y = t.pos(p)
    assert(x == expect_x and y == expect_y, why .. ": got " .. x .. "," .. y)
end

local function take(p: number, x: number, y: number, id: string): ()
    if t.hands(p).held ~= nil then
        t.drop(p)
        t.run_ticks(2)
    end
    local item = assert(t.target_at(p, x, y, id), "missing " .. id .. " at " .. x .. "," .. y)
    t.click(p, x, y, item)
    t.run_ticks(2)
    assert(t.hands(p).held == id, "expected to hold " .. id)
end

local function has_message(lines: { string }, want: string): boolean
    for _, line in lines do
        if line == want then
            return true
        end
    end
    return false
end

local function has_hint(p: number, target: SpecObservedTarget, id: string): boolean
    for _, row in t.action_hints(p, target) do
        if row.id == id then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------
-- Scenario 1: One-sided blocking (movement + gas) while sight passes.
-- A plain window sits on the east edge of (2, 2), separating the west
-- room (x=1..2) from the east room (x=3..5) while leaving the north,
-- south, and west edges of (2, 2) completely open.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "directional window barrier",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#..#..#",
                "#.....#",
                "#..#..#",
                "#######",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (2, 2, "window", { "dir": "east" }),
            ],
            items: [
                (4, 2, "toolbox"),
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

local p = t.join()
t.tick()

assert(sprite_of(p, 2, 2, "window") == "window_e", "east-facing window draws window_e")

-- Player passes all three open edges of (2, 2), then is blocked on the east edge.
step_to(p, "south", 2, 2, "north edge of (2,2) is open")
step_to(p, "south", 2, 3, "south edge of (2,2) is open")
step_to(p, "north", 2, 2, "returning north across open south edge")
step_to(p, "west", 1, 2, "west edge of (2,2) is open")
step_to(p, "east", 2, 2, "returning east across open west edge")
step_to(p, "east", 2, 2, "east face of (2,2) blocks walking into (3,2)")

-- Sight passes cleanly through the directional window into the east room.
assert(t.target_at(p, 4, 2, "toolbox") ~= nil, "sight passes through directional window")

-- Gas spreads through the open edges of (2, 2) but stays sealed off from the east room.
assert(t.foul_room(2, 2, "co2", atmos_cell.cell_moles(16.0)), "staged CO2 on west side")
t.run_seconds(3.0)
local open_gas = assert(t.room_gas(2, 1), "west room holds gas")
local sealed_gas = assert(t.room_gas(3, 2), "east room holds gas")
assert((open_gas.co2 or 0) > 0.5, "gas crosses open north edge of window tile")
assert((sealed_gas.co2 or 0) < 0.001, "east face seals gas out of (3,2)")

-- ---------------------------------------------------------------
-- Scenario 2: Corner booth coexistence with a windoor + edge-aimed
-- material construction + rival refusal on an already-taken edge.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "directional window corner booth",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (3, 2, "windoor", { "dir": "north", "paint": "left", "access": "" }),
                (3, 2, "window", { "dir": "south" }),
                (3, 2, "window_lead", { "dir": "east" }),
            ],
            items: [
                (1, 2, "reinforced_lead_glass", { "units": 2 }),
                (2, 1, "glass", { "units": 1 }),
                (3, 1, "crowbar"),
                (4, 1, "rglass", { "units": 5 }),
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

p = t.join()
t.tick()

assert(t.door_on_face(3, 2, "north") ~= nil, "windoor owns the north edge")
assert(sprite_of(p, 3, 2, "window") == "window_s", "south directional window coexists on (3,2)")
assert(sprite_of(p, 3, 2, "window_lead") == "window_lead_e", "east lead window coexists on (3,2)")

-- Build a fourth face (reinforced lead window) on the free west edge from (2, 2).
take(p, 1, 2, "reinforced_lead_glass")
ui_controls.build(p, "reinforced_lead_glass", "window_reinforced_lead", 3, 2)
t.run_seconds(1.0)
assert(
    sprite_of(p, 3, 2, "window_reinforced_lead") == "window_reinforced_lead_w",
    "built reinforced lead window claims the builder's west edge"
)
t.drop(p)
t.run_ticks(2)
assert(
    t.stack_count(assert(t.target_at(p, 2, 2, "reinforced_lead_glass"))) == 1,
    "building one directional window spends exactly 1 sheet"
)
step_to(p, "east", 2, 2, "newly built west window blocks stepping into (3,2)")

-- Attempting to build another window across the closed west pane is blocked
-- at touch reach without spending the sheet or spawning a second window.
take(p, 2, 1, "glass")
t.messages(p)
ui_controls.build(p, "glass", "window", 3, 2)
t.run_ticks(4)
assert(
    sprite_of(p, 3, 2, "window") == "window_s",
    "closed west window prevents double-glazing its edge"
)
assert(t.hands(p).held == "glass", "blocked window build spends no glass")

-- Step around to (3, 1) and pry the unpowered north windoor open so (3, 2) is
-- reachable across the already-taken north edge, exercising material_build's rival checks.
step_to(p, "north", 2, 1, "step north to (2,1)")
step_to(p, "east", 3, 1, "step east to (3,1)")
take(p, 3, 1, "crowbar") -- drops glass at (3, 1)
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "windoor")))
t.run_seconds(1.0)
assert(assert(t.door_on_face(3, 2, "north")).open, "north windoor pries open for reach")

take(p, 3, 1, "glass")
t.messages(p)
ui_controls.build(p, "glass", "window", 3, 2)
t.run_ticks(4)
assert(
    has_message(t.messages(p), "There is already a window or door on that edge!"),
    "duplicate window on taken edge is refused"
)
assert(t.hands(p).held == "glass", "refused window build spends no glass")

take(p, 4, 1, "rglass")
t.messages(p)
ui_controls.build(p, "rglass", "windoor_assembly", 3, 2)
t.run_ticks(4)
assert(
    has_message(t.messages(p), "There is already a door in that location!"),
    "windoor build refuses an already-taken edge"
)
assert(t.hands(p).held == "rglass", "refused windoor build spends no rglass")

-- ---------------------------------------------------------------
-- Scenario 3: Plain (`window`) and lead (`window_lead`) two-step
-- disassembly (screwdriver -> crowbar yields 1 sheet).
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "plain and lead window teardown",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (3, 2, "window", { "dir": "west" }),
                (1, 2, "window_lead", { "dir": "east" }),
            ],
            items: [
                (2, 1, "screwdriver"),
                (2, 3, "crowbar"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

p = t.join()
t.tick()

assert(sprite_of(p, 3, 2, "window") == "window_w", "plain window wears west art")
assert(sprite_of(p, 1, 2, "window_lead") == "window_lead_e", "lead window wears east art")

take(p, 2, 1, "screwdriver")
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "window")))
t.run_seconds(3.5)
assert(t.ledger_has("StructureStep", "window", "unsealed"), "screwdriver unseals plain window")

t.click(p, 1, 2, assert(t.target_at(p, 1, 2, "window_lead")))
t.run_seconds(3.5)
assert(t.ledger_has("StructureStep", "window_lead", "unsealed"), "screwdriver unseals lead window")

take(p, 2, 3, "crowbar")
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "window")))
t.run_seconds(10.5)
assert(t.target_at(p, 3, 2, "window") == nil, "plain window removed after prying")
assert(t.item_at(3, 2, "glass") ~= nil, "plain window yields glass")
assert(t.stack_count(assert(t.target_at(p, 3, 2, "glass"))) == 1, "plain window yields 1 glass sheet")

t.click(p, 1, 2, assert(t.target_at(p, 1, 2, "window_lead")))
t.run_seconds(10.5)
assert(t.target_at(p, 1, 2, "window_lead") == nil, "lead window removed after prying")
assert(t.item_at(1, 2, "lead_glass") ~= nil, "lead window yields lead_glass")
assert(t.stack_count(assert(t.target_at(p, 1, 2, "lead_glass"))) == 1, "lead window yields 1 lead glass sheet")

-- ---------------------------------------------------------------
-- Scenario 4: Reinforced (`window_reinforced`) and reinforced lead
-- (`window_reinforced_lead`) five-tool disassembly yields 1 sheet.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "reinforced window teardown",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (3, 2, "window_reinforced", { "dir": "west" }),
                (1, 2, "window_reinforced_lead", { "dir": "east" }),
            ],
            items: [
                (1, 1, "welder"),
                (2, 1, "screwdriver"),
                (3, 1, "crowbar"),
                (1, 3, "wirecutters"),
                (3, 3, "wrench"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

p = t.join()
t.tick()

local rwin = assert(t.target_at(p, 3, 2, "window_reinforced"))
local rlead = assert(t.target_at(p, 1, 2, "window_reinforced_lead"))
assert(sprite_of(p, 3, 2, "window_reinforced") == "rwindow_w", "reinforced window wears west art")
assert(
    sprite_of(p, 1, 2, "window_reinforced_lead") == "window_reinforced_lead_e",
    "reinforced lead window wears east art"
)
assert(has_hint(p, rwin, "heat_reinforced_glass"), "reinforced window hints lit welder first")
assert(has_hint(p, rlead, "heat_reinforced_glass"), "reinforced lead window hints lit welder first")

-- Step 1: lit welder (15 s)
take(p, 1, 1, "welder")
t.use_self(p)
t.tick()
t.click(p, 3, 2, rwin)
t.run_seconds(15.5)
assert(t.ledger_has("StructureStep", "window_reinforced", "heated"), "welder heats rwindow screws")
t.click(p, 1, 2, rlead)
t.run_seconds(15.5)
assert(t.ledger_has("StructureStep", "window_reinforced_lead", "heated"), "welder heats rlead screws")
t.use_self(p)
t.tick()

-- Step 2: screwdriver (5 s)
take(p, 2, 1, "screwdriver")
t.click(p, 3, 2, rwin)
t.run_seconds(5.5)
assert(t.ledger_has("StructureStep", "window_reinforced", "unscrewed"), "screwdriver backs out rwindow screws")
t.click(p, 1, 2, rlead)
t.run_seconds(5.5)
assert(t.ledger_has("StructureStep", "window_reinforced_lead", "unscrewed"), "screwdriver backs out rlead screws")

-- Step 3: crowbar (4 s)
take(p, 3, 1, "crowbar")
t.click(p, 3, 2, rwin)
t.run_seconds(4.5)
assert(t.ledger_has("StructureStep", "window_reinforced", "popped"), "crowbar pops rwindow panel")
t.click(p, 1, 2, rlead)
t.run_seconds(4.5)
assert(t.ledger_has("StructureStep", "window_reinforced_lead", "popped"), "crowbar pops rlead panel")

-- Step 4: wirecutters (2 s)
take(p, 1, 3, "wirecutters")
t.click(p, 3, 2, rwin)
t.run_seconds(2.5)
assert(t.ledger_has("StructureStep", "window_reinforced", "cut"), "cutters snip rwindow bars")
t.click(p, 1, 2, rlead)
t.run_seconds(2.5)
assert(t.ledger_has("StructureStep", "window_reinforced_lead", "cut"), "cutters snip rlead bars")

-- Step 5: wrench (4 s) -> removes window and yields 1 reinforced sheet
take(p, 3, 3, "wrench")
t.click(p, 3, 2, rwin)
t.run_seconds(4.5)
assert(t.target_at(p, 3, 2, "window_reinforced") == nil, "reinforced window removed")
assert(t.item_at(3, 2, "rglass") ~= nil, "reinforced window yields rglass")
assert(t.stack_count(assert(t.target_at(p, 3, 2, "rglass"))) == 1, "reinforced window yields 1 rglass sheet")

t.click(p, 1, 2, rlead)
t.run_seconds(4.5)
assert(t.target_at(p, 1, 2, "window_reinforced_lead") == nil, "reinforced lead window removed")
assert(t.item_at(1, 2, "reinforced_lead_glass") ~= nil, "reinforced lead window yields reinforced_lead_glass")
assert(
    t.stack_count(assert(t.target_at(p, 1, 2, "reinforced_lead_glass"))) == 1,
    "reinforced lead window yields 1 reinforced_lead_glass sheet"
)

-- ---------------------------------------------------------------
-- Scenario 5: All four cardinal facings of directional windows,
-- windoors, secure windoors, and anchored windoor assemblies load
-- and draw cleanly with `facing_visual_layers` declared.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "directional edge facings",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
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
            structures: [
                (1, 1, "player_spawn"),
                (2, 1, "window", { "dir": "north" }),
                (3, 1, "window", { "dir": "south" }),
                (4, 1, "window", { "dir": "east" }),
                (5, 1, "window", { "dir": "west" }),
                (2, 3, "windoor", { "dir": "north" }),
                (3, 3, "windoor", { "dir": "south" }),
                (4, 3, "windoor", { "dir": "east" }),
                (5, 3, "windoor", { "dir": "west" }),
                (2, 4, "windoor_secure", { "dir": "north" }),
                (3, 4, "windoor_secure", { "dir": "south" }),
                (4, 4, "windoor_secure", { "dir": "east" }),
                (5, 4, "windoor_secure", { "dir": "west" }),
                (2, 5, "windoor_assembly_anchored", { "dir": "north" }),
                (3, 5, "windoor_assembly_anchored", { "dir": "south" }),
                (4, 5, "windoor_assembly_anchored", { "dir": "east" }),
                (5, 5, "windoor_assembly_anchored", { "dir": "west" }),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

p = t.join()
t.tick()

local facing_columns: { { x: number, suffix: string } } = {
    { x = 2, suffix = "n" },
    { x = 3, suffix = "s" },
    { x = 4, suffix = "e" },
    { x = 5, suffix = "w" },
}
for _, col in facing_columns do
    assert(sprite_of(p, col.x, 1, "window") == "window_" .. col.suffix, "window " .. col.suffix)
    assert(
        sprite_of(p, col.x, 3, "windoor") == "windoor_left_closed_" .. col.suffix,
        "windoor " .. col.suffix
    )
    assert(
        sprite_of(p, col.x, 4, "windoor_secure") == "windoor_secure_left_closed_" .. col.suffix,
        "windoor_secure " .. col.suffix
    )
    assert(
        sprite_of(p, col.x, 5, "windoor_assembly_anchored") == "windoor_frame_left_" .. col.suffix,
        "windoor_assembly_anchored " .. col.suffix
    )
end
