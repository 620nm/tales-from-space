-- Free sides apply only to a hand on the configured axis, never to a bump.
local bench = require("@helpers/access_bench")
type Facing = "north" | "south" | "west" | "east"
local HAND = "lunatic/tfs:windoor_hand"

local function place(x: number, facing: Facing, free: Facing): number
    local knobs = '{ "access": "station.engineering", "dir": "' .. facing .. '", "free_' .. free .. '": true }'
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

local west = place(4, "west", "west")
local function denied_bump(): ()
    local before = #t.ledger_rows("door_denied")
    t.move(west, "east")
    t.run_seconds(0.3)
    assert(#t.ledger_rows("door_denied") == before + 1, "station access still governs a bump")
end
denied_bump()
click(west, "west", true)
click(west, "west", false)
denied_bump()

-- On the anchor the free direction must be the reverse of the installed one.
click(place(5, "north", "north"), "north", false)
click(place(5, "north", "south"), "north", true)
click(place(5, "west", "east"), "west", true)
click(place(4, "south", "west"), "south", false)

-- A diagonal includes the actor's component along the leaf's axis.
local diagonal = place(4, "south", "south")
t.move(diagonal, "south")
t.run_seconds(0.3)
local x, y = t.pos(diagonal)
assert(x == 4 and y == 2, "the player is southwest of the anchor")
click(diagonal, "south", true)
