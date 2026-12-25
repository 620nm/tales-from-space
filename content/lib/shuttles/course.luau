-- How a ship is seen to fly: its own map is laid over the map of its berths and
-- moves along the paths of content/regions/motions.ron. Nothing here decides
-- when a ship leaves or lands (dispatch.luau). A course that is cut short, by
-- a wall on the pad for one, only changes the picture.
local berths = require("@lib/shuttles/berths")
local timings = require("@lib/shuttles/timings")

local course = {}
local TAKEOFF = "takeoff"
local LANDING = "landing"
local HOVER = "hover"
-- Where the landing path begins, seen from the berth: the first frame of
-- `landing` in motions.ron. A path moves a ship on from where it is.
local LANDING_ASTERN = 48
local LANDING_LEVELS = 8
-- The sky slides past the crew this fast, in tiles a second, chosen by eye.
local SKY_SPEED = 6
local SKY_EASE_SECONDS = 4

-- Lays the flight map so that its gate tile is `astern` tiles behind the pad's
-- and `levels` above it, with the bow the way a ship lies there.
local function lay(ship: berths.Frame, pad: berths.Frame, astern: number, levels: number): ()
    -- A map turns about its corner, and x and y are where that corner comes to
    -- stand. On its own map a ship points north.
    local turns = berths.turns(pad)
    local x, y = ship.gate.x + 0.5, ship.gate.y + 0.5
    for _ = 1, turns do
        x, y = -y, x
    end
    sim.chart.place({
        guest = ship.gate.instance,
        base = pad.gate.instance,
        x = pad.gate.x + 0.5 - x + astern * pad.aft_x,
        y = pad.gate.y + 0.5 - y + astern * pad.aft_y,
        heading = 90 * turns,
        height = pad.gate.z - ship.gate.z + levels,
        overlap = "allow",
    })
end

-- Lays the empty flight map over a ship at its berth, so that the ship is still
-- there to see when it has crossed.
function course.ready(ship: berths.Frame, pad: berths.Frame): ()
    lay(ship, pad, 0, 0)
end

function course.takeoff(flight_map: MapInstance): ()
    sim.chart.drive({ guest = flight_map, seconds = timings.TAKEOFF_SECONDS, path = TAKEOFF })
    -- The bow points north on the flight map, so its sky slides south.
    sim.maps.set_drift({ instance = flight_map, x = 0, y = SKY_SPEED, ease_seconds = SKY_EASE_SECONDS })
end

-- From far astern of `pad` down to it. The ship is out of sight at both ends of
-- the step between the two paths.
function course.landing(ship: berths.Frame, pad: berths.Frame): ()
    lay(ship, pad, LANDING_ASTERN, LANDING_LEVELS)
    local flight_map = ship.gate.instance
    sim.chart.drive({ guest = flight_map, seconds = timings.LANDING_SECONDS, path = LANDING })
    sim.maps.set_drift({ instance = flight_map, x = 0, y = 0, ease_seconds = timings.LANDING_SECONDS / 2 })
end

-- One rise and fall over a berth that will not take the ship.
function course.hover(ship: berths.Frame, pad: berths.Frame): ()
    lay(ship, pad, 0, 0)
    sim.chart.drive({ guest = ship.gate.instance, seconds = timings.RETRY_SECONDS, path = HOVER })
end

function course.down(flight_map: MapInstance): ()
    if sim.chart.pose({ guest = flight_map }) then
        sim.chart.remove({ guest = flight_map })
    end
end

return table.freeze(course)
