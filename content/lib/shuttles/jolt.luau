-- Riders feel a takeoff and a landing. Whoever stands is floored for a moment.
-- A passenger on a jump seat only sees the cabin shake.
-- tgstation/code/modules/shuttle/mobile_port/mobile_port.dm:48-51 and
-- shuttle_move_callbacks.dm:321-342.
local berths = require("@lib/shuttles/berths")
local timings = require("@lib/shuttles/timings")

local jolt = {}
jolt.KEY = "jolt"
jolt.EFFECT = "lunatic/tfs:shuttle_jolt"
local SEAT = "shuttle_seat"
local FLOORED = "knockdown"
-- The plans that declare that hold. Asking it of another, such as a ghost or a
-- devil, is an error that ends the jolt for everyone.
local FALLS: { [string]: boolean } = { human = true, android = true, android_shell = true }
local ROW = 65536 -- Wider than any map, so a tile is one number.

-- Runs at the cabin panel, a tick after the deck has moved.
function jolt.fire(ev: TimerFirePayload): ()
    local panel = ev.scope_entity
    local at = if panel then panel.tile else nil
    local route = if panel then berths.route(panel) else nil
    local flight = if route then berths.flight(route) else nil
    if not panel or not at or not route or not flight then
        return
    end
    local bow = berths.bow(panel)
    local hull = berths.hull(route, flight)
    local center = if bow and hull then berths.middle(hull, bow) else nil
    if not bow or not hull or not center then
        return
    end
    sim.visual.emit({ effect = jolt.EFFECT, at = at })
    local reach = berths.reach(hull)
    local seats: { [number]: boolean } = {}
    for _, seat in sim.query.range(center, reach, { prototype = SEAT }) do
        local tile = seat.tile
        if tile then
            seats[tile.y * ROW + tile.x] = true
        end
    end
    for _, body in sim.query.range(center, reach, { kind = "body" }) do
        local tile = body.tile
        if body.alive and tile and berths.under(hull, bow, tile) and not seats[tile.y * ROW + tile.x] then
            local snapshot = sim.body.read(body)
            if snapshot and FALLS[snapshot.plan] then
                body:hold_posture(FLOORED, timings.JOLT_SECONDS)
            end
        end
    end
end

return table.freeze(jolt)
