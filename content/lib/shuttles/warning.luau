-- What a landing pad says and shows before a ship comes down on it.
-- Each step runs at the receiving console, whose own tile is in reach.
local berths = require("@lib/shuttles/berths")
local timings = require("@lib/shuttles/timings")

local warning = {}
warning.START = "warning"
warning.PULSE = "marking"
warning.MESSAGES = "lunatic/tfs:lib.shuttle.approach_"
warning.CLEAR_PAD = "lunatic/tfs:lib.shuttle.clear_pad"
warning.LEDGER_KIND = "lunatic/tfs:landing_warned"
local SOUND = "landing_warning"
local HEARD_TILES = 7

-- Tell whoever stands inside the outline. They may be out of sight of the
-- gate, and a wall does not stop a loudspeaker.
local function clear_pad(gate: TileAddress, hull: berths.Hull): number
    local half_length = hull.length // 2
    local center = sim.map_tile(gate, gate.x, gate.y + half_length, gate.z)
    if not center then
        return 0
    end
    local told = 0
    for _, body in sim.query.range(center, hull.half_width + half_length, { kind = "body" }) do
        local at = body.tile
        if at and berths.under(hull, gate, at) then
            sim.message.send({ recipient = body, message = sim.msg(warning.CLEAR_PAD, {}) })
            told += 1
        end
    end
    return told
end

-- The outline and the tone repeat until the ship has left the air.
function warning.fire(ev: TimerFirePayload): ()
    local console = ev.scope_entity
    local tile = if console then console.tile else nil
    local route = if console then berths.route(console) else nil
    local flight = if route then berths.flight(route) else nil
    if not console or not tile or not route or not flight or flight.target ~= tile.z then
        return
    end
    local gate = berths.gate(console)
    local hull = berths.hull(route, flight)
    if not gate or not hull or berths.level(route, flight) ~= 1 then
        return
    end
    if ev.key == warning.START then
        sim.message.broadcast({
            at = tile,
            radius = HEARD_TILES,
            message = sim.msg(warning.MESSAGES .. route.letter, {
                time = sim.qty(timings.LANDING_WARNING_SECONDS, "s", { decimals = 0 }),
            }),
        })
        sim.ledger.record({
            kind = warning.LEDGER_KIND,
            fields = { console = console, placement = route.placement, on_pad = clear_pad(gate, hull) },
        })
    end
    sim.visual.emit({ effect = hull.marking, at = gate, duration = timings.MARKING_PULSE_SECONDS })
    sim.sound.play({ sound = SOUND, at = gate })
    sim.timer.schedule({
        scope = console,
        id = berths.TIMER,
        key = warning.PULSE,
        delay_seconds = timings.MARKING_PULSE_SECONDS,
        payload = { serial = flight.serial },
    })
end

return table.freeze(warning)
