-- What the pack itself remembers as a direction turns with a ship that lands
-- facing another way (content/lib/shuttles/aboard.luau).
local bench = require("@helpers/shuttle_bench")
local ui_controls = require("@helpers/ui_controls")

local turns = t.content_module("quarter_turns") :: any
assert(turns.compass("north", 1) == "east" and turns.compass("west", 1) == "north" and turns.compass("up", 1) == "up")
local step_x, step_y = turns.step(0, -1, 1)
assert(step_x == 1 and step_y == 0, "north turned once clockwise is east")
step_x, step_y = turns.step(1, 1, 3)
assert(step_x == 1 and step_y == -1, "and a slanted heading keeps its slant")

local FREE = "lunatic/tfs:airlock_free_sides"

-- The courier starts with its bow east, the gate at (13,12), and lands with its
-- bow north at (7,21): three quarters clockwise.
local mechanic = bench.world("a", 7, 11, { terminal_faces_east = true })
t.staff_edit({ Move = { target = t.body_id(mechanic), pos = { x = 8, y = 12, z = 2 } } })

local function leaf(y: number, free: string): number
    local made: any = t.staff_edit({
        Spawn = { kind = "structure", prototype = "windoor_secure", pos = { x = 8, y = y, z = 2 } },
    })
    local entity = assert(tonumber(made.entity), "a leaf aboard")
    t.run_ticks(1)
    t.staff_edit({ Property = { target = entity, path = "latch.free_" .. free, value = true } })
    return entity
end
leaf(10, "south")
leaf(14, "north")
local made: any = t.staff_edit({
    Spawn = { kind = "structure", prototype = "windoor_assembly_anchored", pos = { x = 9, y = 12, z = 2 } },
})
local frame = assert(tonumber(made.entity), "a frame aboard")
t.run_ticks(1)
t.staff_edit({ Property = { target = frame, path = "state", value = '"left_wired"' } })

-- A board set to let people out to the south and the east goes into the frame.
t.give(mechanic, "airlock_electronics")
t.use_self(mechanic)
t.run_ticks(2)
for _, id in { "toggle_free_south", "toggle_free_east" } do
    for index, offer in ui_controls.rows(ui_controls.state(mechanic).actions or {}) do
        if offer.id == id then
            ui_controls.press(mechanic, "/action/" .. (index - 1), nil, t.ui_document(mechanic))
        end
    end
    t.run_ticks(2)
end
t.ui_close(mechanic)
t.click(mechanic, 9, 12, assert(t.target_at(mechanic, 9, 12, "windoor_assembly_anchored")))
t.run_seconds(4.5)
assert(t.field(frame, FREE) == "south,east", "the frame keeps the board's sides: " .. tostring(t.field(frame, FREE)))
assert(#t.ledger_rows("region_moved") == 0, "all before the launch")

t.run_seconds(bench.FLIGHT_SECONDS + 5)
bench.clean()
assert(#t.ledger_rows("region_moved") == 2, "the ship is down")
local first = assert(t.door_on_face(5, 26, "east"), "the leaf turned with the deck")
assert(first.latches.free_east and not first.latches.free_west, "its free side faces the same way aboard")
local second = assert(t.door_on_face(9, 26, "east"))
assert(second.latches.free_west and not second.latches.free_east, "and so does the other's")
for _, dir in { "north", "south" } do
    assert(not first.latches["free_" .. dir] and not second.latches["free_" .. dir], "nothing is left " .. dir)
end
assert(t.field(frame, FREE) == "north,east", "the board turned in its frame: " .. tostring(t.field(frame, FREE)))
