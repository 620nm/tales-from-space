-- The doors between a ship and its berth: the glass gangway door on the station
-- and the hatch aboard. They are shut and bolted for a flight. They never decide
-- whether a ship flies: dispatch.luau gives them a grace, then leaves.
local berths = require("@lib/shuttles/berths")
local timings = require("@lib/shuttles/timings")

local doors = {}
local BOLT_REQUEST = "lunatic/tfs:berth/bolt"
local CLOSE_REQUEST = "lunatic/tfs:berth/close"
local PUSHED = "doorway_cleared"

-- `cells` is the doorway. Whoever is in it is put on `beside`, on the side of
-- the hull they are nearer to, or `behind` that when it is taken.
export type Leaf = {
    read door: DoorState,
    read cells: { TileAddress },
    read beside: TileAddress?,
    read behind: TileAddress?,
}

local function gangway(console: Handle?): Leaf?
    local tile = if console then berths.relative(console, -1, 0) else nil
    local door = if tile then sim.door.at(tile) else nil
    if console and tile and door and door.subject.prototype == "airlock" then
        return {
            door = door,
            cells = { tile },
            beside = berths.relative(console, -1, -1),
            behind = berths.relative(console, -1, -2),
        }
    end
    return nil
end

-- Both tiles of the hatch are the ship's, and the outer one is as near to the
-- cabin as to the station: aboard on a tie.
local function hatch(panel: Handle?): Leaf?
    if not panel then
        return nil
    end
    local outer, inner = berths.relative(panel, 1, -3), berths.relative(panel, 1, -2)
    local door = if outer then sim.door.at(outer) else nil
    if outer and inner and door and door.subject.prototype == "shuttle_hatch" then
        return {
            door = door,
            cells = { outer, inner },
            beside = berths.relative(panel, 1, -1),
            behind = berths.relative(panel, 1, 0),
        }
    end
    return nil
end

-- The hatch and the gangways of `levels`. One that is gone is simply not there.
function doors.leaves(route: berths.Route, flight: berths.Flight, levels: { number }): { Leaf }
    local found: { Leaf } = {}
    if flight.hold then
        return found
    end
    found[1] = hatch(sim.resolve(flight.panel))
    for _, level in levels do
        found[#found + 1] = gangway(berths.dock(route, level))
    end
    return found
end

local function bolt(door: DoorState, on: boolean): ()
    sim.latch.set({ subject = door.subject, request_id = BOLT_REQUEST, latch = "bolted", on = on })
end

-- Orders every leaf shut and bolted, and answers how long to wait before the
-- next look: nil once nothing is left to order. A leaf without power is shut by
-- force and stays unbolted.
function doors.secure(leaves: { Leaf }): number?
    local wait: number? = nil
    for _, leaf in leaves do
        local door = leaf.door
        if door.moving then
            wait = wait or timings.BOLT_SECONDS
        elseif door.open then
            sim.door.close({ subject = door.subject, request_id = CLOSE_REQUEST, force = true })
            wait = timings.DOOR_RETRY_SECONDS
        elseif door.powered and not door.latches.bolted then
            bolt(door, true)
            wait = wait or timings.BOLT_SECONDS
        end
    end
    return wait
end

-- Puts whoever and whatever stands in an open doorway beside it, unharmed.
function doors.sweep(leaves: { Leaf }): ()
    for _, leaf in leaves do
        local beside = leaf.beside
        if not beside or not (leaf.door.open or leaf.door.moving) then
            continue
        end
        for _, cell in leaf.cells do
            for _, thing in sim.query.range(cell, 0) do
                local body = thing.kind == "body"
                if thing.tile == cell and thing ~= leaf.door.subject and (body or (thing.kind ~= "item" and not thing.anchored)) then
                    sim.entity.transfer({ entity = thing, to = beside, fallback_to = leaf.behind, reason = PUSHED })
                end
            end
        end
    end
end

-- Opens the bolts at a berth. Without power on either side both stay shut, so
-- nobody steps out of a ship into a door that will not open.
function doors.release(leaves: { Leaf }): "clear" | "waiting" | "power"
    local result: "clear" | "waiting" = "clear"
    for _, leaf in leaves do
        if not leaf.door.powered then
            return "power"
        elseif leaf.door.moving then
            result = "waiting"
        end
    end
    for _, leaf in leaves do
        if leaf.door.latches.bolted then
            result = "waiting"
            if not leaf.door.moving then
                bolt(leaf.door, false)
            end
        end
    end
    return result
end

return table.freeze(doors)
