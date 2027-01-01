-- The doors between a ship and its berth: the glass gangway door on the station
-- and the hatch aboard. They are shut and bolted for a flight. They never decide
-- whether or when a ship flies: dispatch.luau shuts them just before the launch,
-- on whoever is in the way.
local door_crush = require("@lib/door_crush")
local observe = require("@lib/observation/observe")
local berths = require("@lib/shuttles/berths")
local crush = require("@lib/shuttles/crush")
local timings = require("@lib/shuttles/timings")

local doors = {}
local BOLT_REQUEST = "lunatic/tfs:berth/bolt"
local CLOSE_REQUEST = "lunatic/tfs:berth/close"
local PUSHED = "doorway_cleared"
-- How many the field that remembers them holds (berth_console.luau).
doors.MAX_CRUSHED = 16

-- `cells` is the doorway. Whoever is in it is put on `beside`, on the side of
-- the hull they are nearer to, or `behind` that when it is taken.
export type Leaf = {
    read door: DoorState,
    read cells: { TileAddress },
    read beside: TileAddress?,
    read behind: TileAddress?,
}

local function gangway(pad: berths.Frame?): Leaf?
    local tile = if pad then berths.at(pad, 0, -1) else nil
    local door = if tile then sim.door.at(tile) else nil
    if pad and tile and door and door.subject.prototype == "airlock" then
        return {
            door = door,
            cells = { tile },
            beside = berths.at(pad, 0, -2),
            behind = berths.at(pad, 0, -3),
        }
    end
    return nil
end

-- Both tiles of the hatch are the ship's, and the outer one is as near to the
-- cabin as to the station: aboard on a tie.
local function hatch(deck: berths.Frame?): Leaf?
    if not deck then
        return nil
    end
    local outer, inner = deck.gate, berths.at(deck, 0, 1)
    local door = sim.door.at(outer)
    if inner and door and door.subject.prototype == "shuttle_hatch" then
        return {
            door = door,
            cells = { outer, inner },
            beside = berths.at(deck, 0, 2),
            behind = berths.at(deck, 0, 3),
        }
    end
    return nil
end

-- The hatch and the gangways of `stops`. One that is gone is simply not there.
function doors.leaves(route: berths.Route, flight: berths.Flight, stops: { berths.Stop }): { Leaf }
    local found: { Leaf } = {}
    if flight.hold then
        return found
    end
    found[1] = hatch(berths.deck(route, flight))
    for _, stop in stops do
        found[#found + 1] = gangway(berths.pad(route, flight, stop))
    end
    return found
end

-- The hatch and the gangway of a ship that lies like this.
function doors.at(deck: berths.Frame): { Leaf }
    local found: { Leaf } = {}
    found[1] = hatch(deck)
    found[#found + 1] = gangway(deck)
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

-- The last rider has left the hull as soon as they reach this station tile.
-- Wait for them to clear it before closing this door alone.
function doors.after_exit(route: berths.Route, flight: berths.Flight): number?
    local leaf = gangway(berths.pad(route, flight, "apron"))
    if not leaf then
        return nil
    end
    local bodies = sim.query.things({
        center = leaf.cells[1],
        shape = { circle = { radius = 0 } },
        filter = { placement = "placed", kind = "body" },
    })
    if bodies.cut_short or bodies.next_cursor then
        return timings.BOLT_SECONDS
    end
    for _, body in bodies.rows do
        if not sim.tag.has({ entity = body, tag = observe.BODY_TAG }) then
            return timings.BOLT_SECONDS
        end
    end
    return doors.secure({ leaf })
end

-- Whom the doors have crushed since the last departure, and who ordered it.
type Closing = { crushed: { EntityRef }, read sender: string?, read sender_name: string? }
type Obstruction = { thing: Handle, body: boolean, leaf: Leaf, beside: TileAddress }

-- What a closing door has to clear, asked by kind: a heap of loose items on the
-- tile must not crowd a person out of the answer.
local CLEARED: { EntityKind } = { "body", "structure", "machine" }
table.freeze(CLEARED)

-- Survey every leaf before ordering the first transfer. On an interrupted
-- survey leave all the doors and their occupants alone until the next look.
local function obstructions(leaves: { Leaf }): { Obstruction }?
    local found: { Obstruction } = {}
    for _, leaf in leaves do
        local beside = leaf.beside
        if not beside or not leaf.door.open or leaf.door.moving then
            continue
        end
        for _, cell in leaf.cells do
            for _, kind in CLEARED do
                local occupants = sim.query.things({
                    center = cell,
                    shape = { circle = { radius = 0 } },
                    filter = { placement = "placed", kind = kind },
                })
                if occupants.cut_short or occupants.next_cursor then
                    return nil
                end
                local body = kind == "body"
                for _, thing in occupants.rows do
                    if thing.tile ~= cell or thing == leaf.door.subject or (not body and thing.anchored) then
                        continue
                    end
                    found[#found + 1] = { thing = thing, body = body, leaf = leaf, beside = beside }
                end
            end
        end
    end
    return found
end

-- Nil asks for another look before shutting anything. Otherwise report whether
-- a new crush must be saved. A person is crushed at most once per departure.
function doors.sweep(leaves: { Leaf }, flight: Closing): boolean?
    local pending = obstructions(leaves)
    if not pending then
        return nil
    end
    local crushed = false
    for _, entry in pending do
        local thing, leaf = entry.thing, entry.leaf
        if entry.body and #flight.crushed < doors.MAX_CRUSHED then
            local ref = thing:ref()
            if not table.find(flight.crushed, ref) then
                local closer = { mind = crush.sender(flight), name = flight.sender_name }
                if door_crush.close_on(thing, leaf.door.subject, closer) then
                    flight.crushed[#flight.crushed + 1] = ref
                    crushed = true
                end
            end
        end
        sim.entity.transfer({ entity = thing, to = entry.beside, fallback_to = leaf.behind, reason = PUSHED })
    end
    return crushed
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
