-- The ship newcomers arrive on. Its deck is found through the console that keeps
-- its trip, so it is the same ship at a berth, in the air and at a spot.
local berths = require("@lib/shuttles/berths")

local arrivals = {}

local PLACEMENT = "arrivals"
local HOME = "apron_a"

export type OnDeck = (at: TileAddress) -> boolean

-- Tells which tiles are on its deck now, or nil in a round without such a ship.
function arrivals.deck(): OnDeck?
    local home = berths.home(HOME)
    local route: berths.Route? = nil
    local flight: berths.Flight? = nil
    if home then
        route, flight = berths.serving(home, PLACEMENT)
    end
    local frame = if route and flight then berths.deck(route, flight) else nil
    if not flight or not frame then
        return nil
    end
    local hull = berths.hull(flight)
    return function(at: TileAddress): boolean
        return berths.under(hull, frame, at)
    end
end

return table.freeze(arrivals)
