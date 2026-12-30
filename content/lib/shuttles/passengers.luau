-- The station's two passenger services. The opening warning precedes A's flight map.
local observe = require("@lib/observation/observe")
local berths = require("@lib/shuttles/berths")
local timings = require("@lib/shuttles/timings")

local passengers = {}
passengers.EMPTY = "empty"

type Waiting = { ground: EntityRef, rider: EntityRef? }

-- Mode policy for this round. The console owns the deadlines and position.
local station = false
-- One known rider is enough to hold the ship. A timer covers lost notices.
local watching: Waiting? = nil

local function aboard(route: berths.Route, deck: berths.Frame, hull: berths.Hull, body: Handle): boolean
    local at = body.site
    return at ~= nil and berths.owns(route.placement, hull, deck, at)
        and not sim.tag.has({ entity = body, tag = observe.BODY_TAG })
end

local function check_after(ground: Handle, seconds: number): ()
    sim.timer.schedule({
        scope = ground,
        id = berths.TIMER,
        key = passengers.EMPTY,
        delay_seconds = seconds,
        payload = { serial = 0 },
    })
end

function passengers.prepare(): ()
    station = true
end

function passengers.scheduled(route: berths.Route): boolean
    return station and (route.letter == "a" or route.letter == "b")
end

-- A late wake gets the first available tick.
function passengers.remaining(deadline: number): number
    local ticks = deadline - sim.tick()
    return sim.seconds(if ticks > 0 then ticks else 1)
end

function passengers.check(ground: Handle): ()
    watching = nil
    check_after(ground, sim.seconds(1))
end

function passengers.location_changed(ev: EntityLocationChangedPayload): ()
    local wait = watching
    if not wait then
        return
    end
    local rider = if wait.rider then sim.resolve(wait.rider) else nil
    if rider and rider ~= ev.entity then
        return
    end
    -- The next tick sees everyone who stepped off together.
    local ground = sim.resolve(wait.ground)
    if ground then
        passengers.check(ground)
    else
        watching = nil
    end
end

-- A person in a locker rides with it. On the open deck count even bodies that
-- no longer have a player, but never an observer watching someone else.
function passengers.empty(route: berths.Route, flight: berths.Flight): (boolean, Handle?)
    local deck, hull = berths.deck(route, flight), berths.hull(flight)
    local center = if deck then berths.middle(hull, deck) else nil
    if not deck or not center then
        return false, nil
    end
    local nearby = berths.nearby_bodies(hull, center)
    if not nearby then
        return false, nil
    end
    for _, body in nearby do
        if aboard(route, deck, hull, body) then
            return false, body
        end
    end
    for _, mind in sim.query.minds({ current = true }) do
        local player = mind.player
        local body = if player then player.body else nil
        if body and aboard(route, deck, hull, body) then
            return false, body
        end
        local prior = mind.prior
        if prior and prior ~= body and prior.alive and aboard(route, deck, hull, prior) then
            return false, prior
        end
    end
    return true, nil
end

function passengers.wait(ground: Handle, rider: Handle?): ()
    -- A rider without a tile can move when their holder does.
    watching = { ground = ground:ref(), rider = if rider and rider.tile then rider:ref() else nil }
    check_after(ground, timings.EXPECT_SECONDS)
end

function passengers.clear(): ()
    watching = nil
end

return table.freeze(passengers)
