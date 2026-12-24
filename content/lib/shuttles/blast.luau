-- The engines' blast on the ground round a pad: snow driven outward from the
-- hull's own outline (content/wind_sources.luau). A takeoff also pushes whoever
-- stands beside the hull. A landing pushes nobody, so whoever is under it stays.
local berths = require("@lib/shuttles/berths")

local blast = {}
blast.LANDING = "landing_blast"

-- One blast to a pad. A mod's keys span every map, so the key names the tile.
local function pad_key(pad: TileAddress): string
    return "shuttle_blast:" .. pad.absolute_x .. "," .. pad.absolute_y .. "," .. pad.z
end

local function start(console: Handle, route: berths.Route, flight: berths.Flight, stage: "takeoff" | "landing"): ()
    local gate = berths.gate(console)
    local hull = berths.hull(route, flight)
    local middle = if gate and hull then berths.middle(hull, gate) else nil
    if gate and hull and middle then
        sim.wind.start({ key = pad_key(gate), source = stage .. "_" .. hull.blast, tile = middle })
    end
end

-- The ship has just left this console's pad.
function blast.takeoff(console: Handle, route: berths.Route, flight: berths.Flight): ()
    start(console, route, flight, "takeoff")
end

-- Runs at the console a ship is coming down to, and blows until it is down.
function blast.fire(ev: TimerFirePayload): ()
    local console = ev.scope_entity
    local tile = if console then console.tile else nil
    local route = if console then berths.route(console) else nil
    local flight = if route then berths.flight(route) else nil
    if not console or not tile or not route or not flight or flight.target ~= tile.z then
        return
    end
    if berths.level(route, flight) == 1 then
        start(console, route, flight, "landing")
    end
end

function blast.landed(console: Handle): ()
    local gate = berths.gate(console)
    if gate then
        sim.wind.stop({ key = pad_key(gate) })
    end
end

return table.freeze(blast)
