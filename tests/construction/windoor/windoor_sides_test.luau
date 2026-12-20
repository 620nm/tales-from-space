-- Free sides apply only to a hand on the configured axis, never to a bump.
-- A powered leaf lights and lamps each free side on its axis
-- (tg windowdoor.dm:51-61,89-93,113-141).
local bench = require("@helpers/access_bench")
local power = require("@helpers/power")
type Facing = "north" | "south" | "west" | "east"
local HAND = "lunatic/tfs:windoor_hand"

local function place(x: number, facing: Facing, free: Facing?): number
    local flag = if free == nil then "" else ', "free_' .. free .. '": true'
    local knobs = '{ "access": "station.engineering", "dir": "' .. facing .. '"' .. flag .. " }"
    bench.world("manual access", bench.spawn("assistant", x)
        .. ", " .. bench.leaf(5, "windoor_secure", knobs), "")
    local player = t.join("assistant")
    t.run_seconds(1)
    assert(assert(t.door_on_face(5, 1, facing)).powered)
    return player
end

local function click(player: number, facing: Facing, open: boolean): ()
    local target = assert(t.target_at(player, 5, 1, "windoor_secure"))
    t.click(player, 5, 1, target)
    t.tick()
    assert(t.field(target, HAND) == nil, "the hand grant ends with its order")
    t.run_seconds(1)
    local door = assert(t.door_on_face(5, 1, facing))
    assert(door.open == open and not door.moving, "manual verdict on the " .. facing .. " face")
    assert(#t.script_errors() == 0)
end

-- The lamps the player sees on the leaf, space separated, and whether it
-- casts light.
local function lamps(player: number, x: number, y: number): string
    local seen: { string } = {}
    for _, layer in t.seen(player, assert(t.target_at(player, x, y, "windoor_secure"))).layers do
        if layer.sprite:sub(1, 21) == "windoor_unrestricted_" then
            seen[#seen + 1] = layer.sprite
        end
    end
    return table.concat(seen, " ")
end

local function casts_light(player: number, x: number, y: number): boolean
    for _, source in t.light_sources(player) do
        if source[1] == x and source[2] == y then
            return true
        end
    end
    return false
end

local west = place(4, "west", "west")
local function denied_bump(): ()
    local before = #t.ledger_rows("door_denied")
    t.move(west, "east")
    t.run_seconds(0.3)
    assert(#t.ledger_rows("door_denied") == before + 1, "station access still governs a bump")
end
denied_bump()
assert(lamps(west, 5, 1) == "windoor_unrestricted_w_w", "the shut leaf lamps its free west side: " .. lamps(west, 5, 1))
assert(casts_light(west, 5, 1), "a free side lights the powered leaf")
click(west, "west", true)
assert(lamps(west, 5, 1) == "windoor_unrestricted_w_w", "the open leaf keeps the lamp: " .. lamps(west, 5, 1))
click(west, "west", false)
denied_bump()

-- Dark, the leaf shows neither (windowdoor.dm:89-93,115).
power.cut({ { 1, 2 } }, { { 2, 2 } })
assert(not assert(t.door_on_face(5, 1, "west")).powered, "the leaf lost power")
t.run_ticks(2)
assert(lamps(west, 5, 1) == "", "a dark leaf shows no lamp")
assert(not casts_light(west, 5, 1), "a dark leaf casts no light")

-- With no free side, no lamp and no light.
local closed = place(4, "west")
assert(lamps(closed, 5, 1) == "" and not casts_light(closed, 5, 1), "a leaf with no free side is unlit")

-- A staff latch write unlamps and relights the leaf like an order.
local staffed = place(4, "west", "west")
click(staffed, "west", true)
click(staffed, "west", false)
local leaf = nil
for _, row in t.ledger_rows("entity_field_set") do
    if row.key == HAND then
        leaf = row.entity
    end
end
assert(type(leaf) == "number", "the hand grant names the leaf: " .. tostring(leaf))
local function staff_latch(side: Facing, on: boolean): ()
    t.staff_edit({ Property = { target = leaf, path = "latch.free_" .. side, value = on } })
    t.run_ticks(2)
end
staff_latch("west", false)
assert(lamps(staffed, 5, 1) == "" and not casts_light(staffed, 5, 1), "a staff-shut side unlights the leaf")
staff_latch("west", true)
assert(lamps(staffed, 5, 1) == "windoor_unrestricted_w_w", "a staff-freed side lamps: " .. lamps(staffed, 5, 1))
assert(casts_light(staffed, 5, 1), "a staff-freed side lights the leaf")
-- A staff-freed side off the leaf's axis is dropped again at once.
staff_latch("north", true)
assert(assert(t.door_on_face(5, 1, "west")).latches.free_north ~= true, "the off-axis north is dropped")
assert(lamps(staffed, 5, 1) == "windoor_unrestricted_w_w", "the axis side keeps its lamp: " .. lamps(staffed, 5, 1))
assert(#t.script_errors() == 0)

-- On the anchor the free direction must be the reverse of the installed one.
click(place(5, "north", "north"), "north", false)
click(place(5, "north", "south"), "north", true)
click(place(5, "west", "east"), "west", true)
-- An off-axis side is switched off at once, so it neither lamps nor lights.
local off_axis = place(4, "south", "west")
assert(assert(t.door_on_face(5, 1, "south")).latches.free_west ~= true, "the off-axis west is dropped")
assert(lamps(off_axis, 5, 1) == "" and not casts_light(off_axis, 5, 1), "a dropped side is unlit")
click(off_axis, "south", false)

-- A diagonal includes the actor's component along the leaf's axis.
local diagonal = place(4, "south", "south")
t.move(diagonal, "south")
t.run_seconds(0.3)
local x, y = t.pos(diagonal)
assert(x == 4 and y == 2, "the player is southwest of the anchor")
click(diagonal, "south", true)

-- The mapped one-way leaf at (5,6) lets an assistant through from its free
-- north side; from the south its close and bump are refused, and the gap
-- at (1,6) loops back.
t.world_file("windoor.ron", 0)
local walker = t.join("assistant")
t.run_seconds(1)
local function walk(steps: { Facing }): ()
    for _, step in steps do
        t.move(walker, step)
        t.run_seconds(0.3)
    end
end
local function at(want_x: number, want_y: number, what: string): ()
    local px, py = t.pos(walker)
    assert(px == want_x and py == want_y, what .. ": " .. px .. "," .. py)
end
local function cell(): SpecDoorState
    return assert(t.door_on_face(5, 6, "north"))
end
walk({ "east", "east", "south", "south", "south", "south", "east", "east" })
at(5, 5, "the walker reaches the free side")
assert(lamps(walker, 5, 6) == "windoor_unrestricted_n_n" and casts_light(walker, 5, 6), "the shut cell lamps north")
t.click(walker, 5, 6, assert(t.target_at(walker, 5, 6, "windoor_secure")))
t.run_seconds(1)
assert(cell().open and lamps(walker, 5, 6) == "windoor_unrestricted_n_n", "the free side opens the lamped cell")
walk({ "south", "south", "north" })
at(5, 6, "the walker passed through")
t.click(walker, 5, 6, assert(t.target_at(walker, 5, 6, "windoor_secure")))
t.run_seconds(1)
assert(cell().open, "the south side cannot close the cell")
walk({ "north" })
t.click(walker, 5, 6, assert(t.target_at(walker, 5, 6, "windoor_secure")))
t.run_seconds(1)
assert(not cell().open, "the free side shuts it again")
walk({ "west", "west", "west", "west", "south", "south", "east", "east", "east", "east", "north" })
at(5, 6, "the loop returns under the cell")
local denied = #t.ledger_rows("door_denied")
walk({ "north" })
assert(#t.ledger_rows("door_denied") == denied + 1, "the return bump is refused")
at(5, 6, "the walker stays south of the cell")
