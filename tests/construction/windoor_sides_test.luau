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
local function lamps(player: number): string
    local seen: { string } = {}
    for _, layer in t.seen(player, assert(t.target_at(player, 5, 1, "windoor_secure"))).layers do
        if layer.sprite:sub(1, 21) == "windoor_unrestricted_" then
            seen[#seen + 1] = layer.sprite
        end
    end
    return table.concat(seen, " ")
end

local function casts_light(player: number): boolean
    for _, source in t.light_sources(player) do
        if source[1] == 5 and source[2] == 1 then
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
assert(lamps(west) == "windoor_unrestricted_w_w", "the shut leaf lamps its free west side: " .. lamps(west))
assert(casts_light(west), "a free side lights the powered leaf")
click(west, "west", true)
assert(lamps(west) == "windoor_unrestricted_w_w", "the open leaf keeps the lamp: " .. lamps(west))
click(west, "west", false)
denied_bump()

-- Dark, the leaf shows neither (windowdoor.dm:89-93,115).
power.cut({ { 1, 2 } }, { { 2, 2 } })
assert(not assert(t.door_on_face(5, 1, "west")).powered, "the leaf lost power")
t.run_ticks(2)
assert(lamps(west) == "", "a dark leaf shows no lamp")
assert(not casts_light(west), "a dark leaf casts no light")

-- With no free side, no lamp and no light.
local closed = place(4, "west")
assert(lamps(closed) == "" and not casts_light(closed), "a leaf with no free side is unlit")

-- On the anchor the free direction must be the reverse of the installed one.
click(place(5, "north", "north"), "north", false)
click(place(5, "north", "south"), "north", true)
click(place(5, "west", "east"), "west", true)
-- An off-axis side is switched off at once, so it neither lamps nor lights.
local off_axis = place(4, "south", "west")
assert(assert(t.door_on_face(5, 1, "south")).latches.free_west ~= true, "the off-axis west is dropped")
assert(lamps(off_axis) == "" and not casts_light(off_axis), "a dropped side is unlit")
click(off_axis, "south", false)

-- A diagonal includes the actor's component along the leaf's axis.
local diagonal = place(4, "south", "south")
t.move(diagonal, "south")
t.run_seconds(0.3)
local x, y = t.pos(diagonal)
assert(x == 4 and y == 2, "the player is southwest of the anchor")
click(diagonal, "south", true)
