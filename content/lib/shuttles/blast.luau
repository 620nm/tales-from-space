-- The engines' blast on the ground round a pad: snow driven outward from the
-- hull's own outline (content/wind_sources.luau). A takeoff also pushes whoever
-- stands beside the hull. A landing pushes nobody, so whoever is under it stays.
local berths = require("@lib/shuttles/berths")
local tile_key = require("@lib/tile_key")

local blast = {}
blast.LANDING = "landing_blast"

-- One blast to a pad. A mod's keys span every map, so the key names the tile.
local function pad_key(pad: TileAddress): string
    return "shuttle_blast:" .. tile_key.of(pad)
end

local function start(route: berths.Route, flight: berths.Flight, stop: berths.Stop, stage: "takeoff" | "landing"): ()
    local pad = berths.pad(route, flight, stop)
    local hull = berths.hull(flight)
    local middle = if pad then berths.middle(hull, pad) else nil
    if pad and middle then
        local source = stage .. "_" .. hull.blast .. (if pad.aft_x == 0 then "" else "_sideways")
        sim.wind.start({ key = pad_key(pad.gate), source = source, tile = middle })
    end
end

-- The ship has just left this berth.
function blast.takeoff(route: berths.Route, flight: berths.Flight, stop: berths.Stop): ()
    start(route, flight, stop, "takeoff")
end

-- Runs at the console that keeps the trip, and blows until the ship is down.
function blast.fire(ev: TimerFirePayload): ()
    local console = ev.scope_entity
    local route = if console then berths.route(console) else nil
    local flight = if route then berths.flight(route) else nil
    if not console or not route or not flight or route.ground ~= console then
        return
    end
    -- One steered by hand is not coming down, unless its pilot sets it down.
    if berths.stop(route, flight) == "transit" and (flight.phase ~= "helm" or flight.descent == "down") then
        start(route, flight, flight.target, "landing")
    end
end

function blast.stop(route: berths.Route, flight: berths.Flight, stop: berths.Stop): ()
    local pad = berths.pad(route, flight, stop)
    if pad then
        sim.wind.stop({ key = pad_key(pad.gate) })
    end
end

-- The same for a ship whose own panel brought it down: its trip, and with it the
-- pad, is lost, but it lies on that pad now.
function blast.down(panel: Handle): ()
    local gate = berths.gate_of(panel)
    if gate then
        sim.wind.stop({ key = pad_key(gate) })
    end
end

return table.freeze(blast)
