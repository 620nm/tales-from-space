-- How a ship is seen to fly: its own map is laid over the map of its berths and
-- moves along the paths of content/regions/motions.ron. Nothing here decides
-- when a ship leaves or lands (dispatch.luau). The move itself lays the map over
-- the berth a ship leaves, and takes it off the one it lands on. A ship on its
-- timetable is not steered, so it flies over or through whatever is in the way.
local berths = require("@lib/shuttles/berths")
local timings = require("@lib/shuttles/timings")

local course = {}
type Pose = { base: MapInstance, x: number, y: number, heading: number, height: number }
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
-- A ship on its way back to its landing path from anywhere else climbs this many
-- levels a second and then crosses this many tiles a second, both on average.
local CLIMB_SPEED = 2
local CROSSING_SPEED = 12

local function fly(flight_map: MapInstance, seconds: number, path: string): ()
    sim.chart.drive({ guest = flight_map, seconds = seconds, path = path, contact = "pass" })
end

-- Where a tile of the ship lies from the corner of its map, turned with it. A map
-- turns about that corner, and on its own map a ship points north.
local function arm(tile: TileAddress, turns: number): (number, number)
    local x, y = tile.x + 0.5, tile.y + 0.5
    for _ = 1, turns do
        x, y = -y, x
    end
    return x, y
end

-- The pose of the flight map with its gate tile `astern` tiles behind the pad's
-- and `levels` above it, and the bow the way a ship lies there.
local function pose_at(ship: berths.Frame, pad: berths.Frame, astern: number, levels: number): Pose
    local turns = berths.turns(pad)
    local x, y = arm(ship.gate, turns)
    return {
        base = pad.gate.instance,
        x = pad.gate.x + 0.5 - x + astern * pad.aft_x,
        y = pad.gate.y + 0.5 - y + astern * pad.aft_y,
        heading = 90 * turns,
        height = pad.gate.z - ship.gate.z + levels,
    }
end

local function place(ship: berths.Frame, pose: Pose): ()
    sim.chart.place({
        guest = ship.gate.instance,
        base = pose.base,
        x = pose.x,
        y = pose.y,
        heading = pose.heading,
        height = pose.height,
        overlap = "allow",
    })
end

local function lay(ship: berths.Frame, pad: berths.Frame, astern: number, levels: number): ()
    place(ship, pose_at(ship, pad, astern, levels))
end

-- Where the ship is when it has turned over its middle to lie as at `pad`.
local function turned(ship: berths.Frame, middle: TileAddress, pad: berths.Frame, now: Pose): Pose
    local from_x, from_y = arm(middle, (now.heading / 90 + 0.5) // 1)
    local to_x, to_y = arm(middle, berths.turns(pad))
    return {
        base = now.base,
        x = now.x + from_x - to_x,
        y = now.y + from_y - to_y,
        heading = 90 * berths.turns(pad),
        height = now.height,
    }
end

function course.takeoff(flight_map: MapInstance): ()
    fly(flight_map, timings.TAKEOFF_SECONDS, TAKEOFF)
    -- The bow points north on the flight map, so its sky slides south.
    sim.maps.set_drift({ instance = flight_map, x = 0, y = SKY_SPEED, ease_seconds = SKY_EASE_SECONDS })
end

-- How long a ship takes from where it is to the start of the landing path: to
-- climb, and then to cross. Nil when it is not over the map of its berths.
function course.home_seconds(hull: berths.Hull, ship: berths.Frame, pad: berths.Frame): (number?, number?)
    local now = sim.chart.pose({ guest = ship.gate.instance })
    local middle = berths.middle(hull, ship)
    if not now or not middle then
        return nil, nil
    end
    local start = pose_at(ship, pad, LANDING_ASTERN, LANDING_LEVELS)
    local from = turned(ship, middle, pad, now)
    local x, y = start.x - from.x, start.y - from.y
    return math.abs(start.height - now.height) / CLIMB_SPEED, math.sqrt(x * x + y * y) / CROSSING_SPEED
end

-- Straight up from wherever the ship is, clear of every roof.
function course.climb(ship: berths.Frame, pad: berths.Frame, seconds: number): ()
    local start = pose_at(ship, pad, LANDING_ASTERN, LANDING_LEVELS)
    if seconds > 0 then
        sim.chart.drive({ guest = ship.gate.instance, seconds = seconds, height = start.height, contact = "pass" })
    end
    sim.maps.set_drift({ instance = ship.gate.instance, x = 0, y = 0, ease_seconds = 1 })
end

-- Up there it turns as it will lie at `pad`, and flies to where its landing begins.
function course.cross(hull: berths.Hull, ship: berths.Frame, pad: berths.Frame, seconds: number): ()
    local guest = ship.gate.instance
    local now = sim.chart.pose({ guest = guest })
    local middle = berths.middle(hull, ship)
    if not now or not middle or seconds <= 0 then
        return
    end
    local start = pose_at(ship, pad, LANDING_ASTERN, LANDING_LEVELS)
    local from = turned(ship, middle, pad, now)
    if from.heading ~= now.heading then
        place(ship, from)
    end
    sim.chart.drive({ guest = guest, seconds = seconds, x = start.x, y = start.y, height = start.height, contact = "pass" })
    -- The sky slides the other way, along the cabin's axes.
    local x, y = (from.x - start.x) / seconds, (from.y - start.y) / seconds
    for _ = 1, (4 - berths.turns(pad)) % 4 do
        x, y = -y, x
    end
    sim.maps.set_drift({ instance = guest, x = x, y = y, ease_seconds = seconds / 4 })
end

-- A ship starting in the air needs this pose committed before its first drive.
function course.approach(ship: berths.Frame, pad: berths.Frame): ()
    lay(ship, pad, LANDING_ASTERN, LANDING_LEVELS)
end

function course.descend(ship: berths.Frame, seconds: number): ()
    local flight_map = ship.gate.instance
    fly(flight_map, seconds, LANDING)
    sim.maps.set_drift({ instance = flight_map, x = 0, y = 0, ease_seconds = seconds / 2 })
end

-- From far astern of `pad` down to it. A ship that has just taken off is out of
-- sight at both ends of the step between the two paths. One that flew home from
-- elsewhere is there already.
function course.landing(ship: berths.Frame, pad: berths.Frame): ()
    course.approach(ship, pad)
    course.descend(ship, timings.LANDING_SECONDS)
end

-- One rise and fall over a berth that will not take the ship.
function course.hover(ship: berths.Frame, pad: berths.Frame): ()
    lay(ship, pad, 0, 0)
    fly(ship.gate.instance, timings.RETRY_SECONDS, HOVER)
end

return table.freeze(course)
