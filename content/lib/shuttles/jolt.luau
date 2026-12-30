-- Riders feel a takeoff and a landing. Whoever stands is floored for a moment.
-- A passenger on a jump seat only sees the cabin shake.
-- tgstation/code/modules/shuttle/mobile_port/mobile_port.dm:48-51 and
-- shuttle_move_callbacks.dm:321-342.
local knockdown = require("@lib/knockdown")
local berths = require("@lib/shuttles/berths")
local timings = require("@lib/shuttles/timings")

local jolt = {}
jolt.KEY = "jolt"
jolt.EFFECT = "lunatic/tfs:shuttle_jolt"
local SEAT = "shuttle_seat"
local ROW = 65536 -- Wider than any map, so a tile is one number.

-- Runs at the cabin panel, a tick after the deck has moved.
function jolt.fire(ev: TimerFirePayload): ()
    local panel = ev.scope_entity
    local at = if panel then panel.tile else nil
    local route, flight = berths.route_and_flight(panel)
    if not panel or not at or not route or not flight then
        return
    end
    local deck = berths.deck(route, flight)
    local hull = berths.hull(flight)
    local center = if deck then berths.middle(hull, deck) else nil
    if not deck or not center then
        return
    end
    sim.visual.emit({ effect = jolt.EFFECT, at = at })
    local circle: QueryShape = { circle = { center = center, radius = berths.reach(hull) } }
    local chairs = sim.query.things({
        shape = circle,
        filter = { placement = "placed", prototype = SEAT },
    })
    if chairs.cut_short or chairs.next_cursor then
        return
    end
    local seats: { [number]: boolean } = {}
    for _, seat in chairs.rows do
        local tile = seat.tile
        if tile then
            seats[tile.y * ROW + tile.x] = true
        end
    end
    local bodies = sim.query.things({
        shape = circle,
        filter = { placement = "placed", kind = "body" },
    })
    if bodies.cut_short or bodies.next_cursor then
        return
    end
    for _, body in bodies.rows do
        local tile = body.tile
        if body.alive and tile and berths.under(hull, deck, tile) and not seats[tile.y * ROW + tile.x] then
            knockdown.floor(body, timings.JOLT_SECONDS)
        end
    end
end

return table.freeze(jolt)
