-- What people read before a ship leaves or lands, however the flight was ordered.
-- Everybody aboard reads it, on the deck or on the roof, and before a launch also
-- whoever sees the ship from close by.
local observe = require("@lib/observation/observe")
local berths = require("@lib/shuttles/berths")
local holes = require("@lib/shuttles/holes")

local call = {}
call.MESSAGES = "lunatic/tfs:lib.shuttle.call_"
call.LINES = table.freeze({ "leaving", "leaving_open", "landing", "beside", "beside_open" })
-- How far from the hull its departure concerns people. Its blast pushes at two.
local BESIDE_TILES = 7

local function apart(a: TileAddress, b: TileAddress): number
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function nearest(tiles: { TileAddress }, at: TileAddress): TileAddress?
    local found: TileAddress? = nil
    for _, hole in tiles do
        if not found or apart(hole, at) < apart(found, at) then
            found = hole
        end
    end
    return found
end

-- The part of the ship a person beside it would see: out of doors its hull, and
-- under a roof, where a wall may hide that, the hole it opens into the room.
local function sight(hull: berths.Hull, deck: berths.Frame, ways_out: { TileAddress }, at: TileAddress): TileAddress?
    local ground = berths.ground_of(hull, deck)
    local side = sim.map_tile(at, math.clamp(at.x, ground.west, ground.east), math.clamp(at.y, ground.north, ground.south), at.z)
    if not side or apart(side, at) > BESIDE_TILES then
        return nil
    end
    local hole = nearest(ways_out, at)
    local state = if hole then sim.tile_state(at) else nil
    return if hole and state and not state.exposed and apart(hole, at) <= BESIDE_TILES then hole else side
end

-- One line for each person. `deck` is how the ship lies now, on whatever map.
function call.give(hull: berths.Hull, deck: berths.Frame, placement: string, leaving: boolean, seconds: number): ()
    local center = berths.middle(hull, deck)
    if not center then
        return
    end
    local ways_out = if leaving then holes.find(deck.gate.instance, placement) else {}
    local open = if #ways_out > 0 then "_open" else ""
    local time = { time = sim.qty(seconds // 1, "s", { decimals = 0 }) }
    local reach = berths.reach(hull) + (if leaving then BESIDE_TILES else 0)
    for up = 0, 1 do
        local middle = sim.map_tile(center, center.x, center.y, center.z + up)
        for _, body in if middle then sim.query.range(middle, reach, { kind = "body" }) else {} do
            local at = body.tile
            if not at or not middle or at.z ~= middle.z or sim.tag.has({ entity = body, tag = observe.BODY_TAG }) then
                continue
            end
            if berths.under_either(hull, deck, at) then
                local line = if leaving then "leaving" .. open else "landing"
                sim.message.send({ recipient = body, message = sim.msg(call.MESSAGES .. line, time) })
            elseif leaving and up == 0 then
                local seen_at = sight(hull, deck, ways_out, at)
                if seen_at then
                    sim.message.send({ recipient = body, message = sim.msg(call.MESSAGES .. "beside" .. open, time), seen_at = seen_at })
                end
            end
        end
    end
end

return table.freeze(call)
