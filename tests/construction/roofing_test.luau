local composition = require("@helpers/composition")
local conduit_channels = require("@helpers/conduit_channels")
local ui_controls = require("@helpers/ui_controls")

-- A roof bears a walker and a cable run but no fixture until a station base is
-- laid over it, and its parapet keeps a walker on it except at an opening
-- (docs/turfs/roofing.md).
t.world_file("rooftop.ron", 7)
local p = t.join()
t.tick()

local function step(direction: "north" | "south" | "east" | "west")
    t.move(p, direction)
    t.run_seconds(1)
end

local function assert_at(x: number, y: number, why: string)
    local at_x, at_y = t.pos(p)
    assert(at_x == x and at_y == y, `{why}: at ({at_x}, {at_y})`)
end

local function take(x: number, y: number, item: string)
    t.click(p, x, y, assert(t.target_at(p, x, y, item)))
    t.run_ticks(2)
    assert(t.hands(p).held == item, "picked up " .. item)
end

-- ---- the parapet stops a step off the edge and the opening lets it by ----
step("south")
assert_at(8, 11, "along the roof")
step("south")
assert_at(8, 12, "out through the opening")
step("north")
assert_at(8, 11, "and back")
step("west")
step("south")
assert_at(7, 11, "the parapet holds the edge")
step("east")
step("north")
assert_at(8, 10, "back in the middle")

-- ---- cable runs on roofing ----
take(8, 10, "cable_coil")
t.use_self(p)
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
t.click_component(p, 7, 10, assert(t.component_instance(7, 10, "roof_membrane")))
t.run_seconds(1.5)
assert(conduit_channels.at(7, 10, "power") == "l1", "roofing supports a cable")

-- ---- a girder waits for a station base, which leaves the roofing under it ----
t.swap_hands(p)
take(9, 10, "metal")
ui_controls.build(p, "metal", "girder", 9, 11)
t.run_seconds(5)
assert(not t.ledger_has("StructureStep", "girder", "built"), "nothing is fastened to roofing")

t.drop(p)
t.run_ticks(2)
take(9, 10, "floor_tile")
t.click_component(p, 9, 11, assert(t.component_instance(9, 11, "roof_membrane")))
t.run_seconds(2)
assert(composition.matches(9, 11, { "roof_membrane", "station_base" }), composition.describe(9, 11))

-- The same girder on the same tile now rises, so the base was what it lacked.
t.drop(p)
t.run_ticks(2)
take(8, 10, "metal")
ui_controls.build(p, "metal", "girder", 9, 11)
t.run_seconds(5)
assert(t.ledger_has("StructureStep", "girder", "built"), "the station base takes a girder")

-- ---- a loose girder is not bolted to bare roofing either ----
t.drop(p)
t.run_ticks(2)
take(8, 9, "wrench")
t.messages(p)
t.click(p, 7, 9, assert(t.target_at(p, 7, 9, "girder")))
t.run_seconds(5)
assert(
    table.find(t.messages(p), "Roofing holds no bolts. Lay plating over it first."),
    "the wrench says what the girder lacks"
)
assert(assert(t.structure_at(7, 9)).state == "displaced", "the girder stays loose")

-- ---- a deck tool answers on bare roofing: erase mode lifts a patch ----
t.drop(p)
t.run_ticks(2)
take(9, 10, "decal_painter")
t.use_self(p)
t.tick()
ui_controls.press(p, "/dial/mode/1")
t.run_ticks(2)
assert(#t.decals_at(9, 9) == 1, "a patch to scrub off")
t.click_component(p, 9, 9, assert(t.component_instance(9, 9, "roof_membrane")))
t.run_seconds(2)
assert(#t.decals_at(9, 9) == 0, "the patch is gone")
