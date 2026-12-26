-- A free side applies only inside an authorized hand interaction.
-- Each side is an indicator latch `free_<dir>`, also its placement flag.
-- tg code/game/machinery/doors/door.dm:331-368 and windowdoor.dm:51-61,89-93,113-141,463-466.
local quarter_turns = require("@lib/quarter_turns")

local sides = {}

local HAND = "lunatic/tfs:windoor_hand"
local LATCH = "free_"
local REQUEST = "lunatic/tfs:windoor/off_axis"
local DIRS: { string } = { "north", "south", "east", "west" }
local REVERSE: { [string]: string } = { north = "south", south = "north", east = "west", west = "east" }
local SUFFIX: { [string]: string } = { north = "n", south = "s", east = "e", west = "w" }
-- tg drops the free sides off the leaf's axis (windowdoor.dm:51-61).
local AXIS: { [string]: { [string]: boolean } } = {
    north = { north = true, south = true },
    south = { north = true, south = true },
    east = { east = true, west = true },
    west = { east = true, west = true },
}

type Latch = { id: string, lamp_indicator: boolean }
type Hand = { actor: EntityRef, tick: number, closing: boolean }

function sides.latches(): { Latch }
    local latches: { Latch } = {}
    for _, dir in DIRS do
        latches[#latches + 1] = { id = LATCH .. dir, lamp_indicator = true }
    end
    return latches
end

-- Each lamp row by leaf facing. An off-axis side never stays on, so its
-- facings wear the unshifted light (assets/sprites/14-windoor.ron).
function sides.lamps(): { [string]: { [string]: string } }
    local lamps: { [string]: { [string]: string } } = {}
    for _, side in DIRS do
        local stem = "windoor_unrestricted_" .. SUFFIX[side]
        local row: { [string]: string } = {}
        for _, facing in DIRS do
            row[facing] = if AXIS[facing][side] then stem .. "_" .. SUFFIX[facing] else stem
        end
        lamps[LATCH .. side] = row
    end
    return lamps
end

function sides.register(): ()
    sim.define("entity_field", HAND, {
        schema = { kind = "record", fields = { actor = "entity", tick = "int", closing = "bool" } },
        replicate = "server",
    })
end

-- Whether the leaf's `free_<dir>` latch is on, on its axis or not.
function sides.is_free(leaf: Handle, dir: string): boolean
    local door = sim.door.state(leaf)
    return door ~= nil and door.latches[LATCH .. dir] == true
end

-- Only the component along the installed axis counts.
function sides.free(leaf: Handle, actor: Handle, door: DoorState): boolean
    local at, from, dir = leaf.tile, actor.tile, leaf.facing
    if at == nil or from == nil or at.instance ~= from.instance or at.z ~= from.z or dir == nil then
        return false
    end
    local side: string?
    if at.x == from.x and at.y == from.y then
        side = REVERSE[dir]
    elseif dir == "north" or dir == "south" then
        side = if at.y == from.y then nil elseif from.y < at.y then "north" else "south"
    elseif dir == "east" or dir == "west" then
        side = if at.x == from.x then nil elseif from.x < at.x then "west" else "east"
    end
    return side ~= nil and door.latches[LATCH .. side] == true
end

-- The leaf's light burns while a free side on its axis is on; the engine
-- adds power (windowdoor.dm:89-93).
function sides.light(leaf: Handle): ()
    local door, axis = sim.door.state(leaf), AXIS[leaf.facing or ""]
    if door == nil or axis == nil then
        return
    end
    local lit = false
    for side in axis do
        lit = lit or door.latches[LATCH .. side] == true
    end
    local light = sim.light.read(leaf)
    if light ~= nil and light.enabled ~= lit then
        sim.light.set({ entity = leaf, enabled = lit })
    end
end

-- Switch off every free side off the leaf's axis, then light the leaf for
-- the sides that stay. Each drop raises `latch.changed` with `on = false`.
local function settle(leaf: Handle): ()
    local door, axis = sim.door.state(leaf), AXIS[leaf.facing or ""]
    if door == nil or axis == nil then
        return
    end
    for _, side in DIRS do
        local id = LATCH .. side
        if not axis[side] and door.latches[id] == true then
            sim.latch.set({ subject = leaf, latch = id, on = false, request_id = REQUEST })
        end
    end
    sides.light(leaf)
end

-- `entity.initialize.done`: settle the placed leaf.
function sides.initialize(ev: EntityInitializeDonePayload): ()
    settle(ev.entity)
end

-- The leaf's deck has turned: the same physical side stays free. The engine has
-- turned the leaf already, so every side set here is on its axis.
function sides.turn(leaf: Handle, quarters: number): ()
    local door = sim.door.state(leaf)
    if door == nil or quarters == 0 then
        return
    end
    for _, dir in DIRS do
        local side = quarter_turns.compass(dir, quarters)
        local free = door.latches[LATCH .. dir] == true
        if free ~= (door.latches[LATCH .. side] == true) then
            sim.latch.set({ subject = leaf, latch = LATCH .. side, on = free, request_id = REQUEST })
        end
    end
end

-- `latch.changed`: any change to a free side, whoever made it, relights the
-- leaf; switching one on also drops it again when it is off the axis.
function sides.latched(ev: LatchChangedPayload): ()
    local leaf = ev.subject
    if not leaf.alive or ev.latch:sub(1, #LATCH) ~= LATCH then
        return
    end
    if ev.on then
        settle(leaf)
    else
        sides.light(leaf)
    end
end

function sides.authorizes(ev: AccessPermissionPayload): boolean
    local hand: Hand? = sim.field.get(ev.subject, HAND)
    return hand ~= nil and ev.actor ~= nil and hand.tick == sim.tick()
        and ev.operation == (if hand.closing then "close" else "open")
        and sim.resolve(hand.actor) == ev.actor
end

-- Door authorization runs synchronously between the ordered set and clear.
-- Distinct effects keep the grant confined to this order, including on refusal.
function sides.click(leaf: Handle, actor: Handle, closing: boolean, grant: boolean, id: string): ()
    if grant then
        sim.field.set({ entity = leaf, key = HAND, value = { actor = actor, tick = sim.tick(), closing = closing } })
    end
    if closing then
        sim.door.close({ subject = leaf, actor = actor, request_id = id })
    else
        sim.door.open({ subject = leaf, actor = actor, request_id = id })
    end
    if grant then
        sim.field.clear({ entity = leaf, key = HAND })
    end
end

return sides
