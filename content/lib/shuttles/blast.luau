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

local function blow(pad: berths.Frame, hull: berths.Hull, stage: "takeoff" | "landing"): boolean
    local middle = berths.middle(hull, pad)
    if middle then
        local source = stage .. "_" .. hull.blast .. (if pad.aft_x == 0 then "" else "_sideways")
        return sim.wind.start({ key = pad_key(pad.gate), source = source, tile = middle }) == nil
    end
    return false
end

local function start(route: berths.Route, flight: berths.Flight, stop: berths.Stop, stage: "takeoff" | "landing"): boolean
    local pad = berths.pad(route, flight, stop)
    return pad ~= nil and blow(pad, berths.hull(flight), stage)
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
        if start(route, flight, flight.target, "landing") then
            flight.blowing = true
            sim.field.set({ entity = console, key = berths.FIELD, value = flight })
        end
    end
end

-- Ends the landing blast if it has begun. The caller saves the trip.
function blast.stop(route: berths.Route, flight: berths.Flight, stop: berths.Stop): ()
    local pad = if flight.blowing then berths.pad(route, flight, stop) else nil
    flight.blowing = nil
    if pad then
        sim.wind.stop({ key = pad_key(pad.gate) })
    end
end

-- Both for a ship whose trip nobody keeps (keeper.luau).
function blast.land(pad: berths.Frame, hull: berths.Hull): ()
    blow(pad, hull, "landing")
end

function blast.still(pad: berths.Frame): ()
    sim.wind.stop({ key = pad_key(pad.gate) })
end

return table.freeze(blast)
