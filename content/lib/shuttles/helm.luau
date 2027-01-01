-- Steering a ship by hand from its cabin panel. The helm borrows a ship that is
-- in the air (dispatch.borrow) and gives it back in the air. It never launches
-- one. `ease` brings it over a whole tile and `set_down` holds it there until
-- the trip's warning starts the descent.
-- The ship's map glides over the map of its berths by `sim.chart.drive`. An
-- order is given only while the speed changes. At a steady speed one long drive
-- runs until a key, an edge or a contact ends it.
local actor_context = require("@lib/closets/actor_context")
local berths = require("@lib/shuttles/berths")
local dispatch = require("@lib/shuttles/dispatch")
local landing_site = require("@lib/shuttles/landing_site")
local tile_steps = require("@lib/tile_steps")
local timings = require("@lib/shuttles/timings")

local helm = {}
helm.FIELD = "lunatic/tfs:helm"
helm.TIMER = "lunatic/tfs:helm_step"
-- Wakes the console that keeps the trip, in case the panel is gone.
helm.WATCH = "helm_watch"
helm.CHANNEL = "helm"
helm.MESSAGES = "lunatic/tfs:lib.helm."
helm.PROTOTYPE = "flight_panel"
helm.LABELS = table.freeze({
    "taken_up", "at_helm", "taken", "not_now", "beyond",
    "off_power", "off_left", "off_body", "off_screen", "off_released", "off_landed",
    "stopped_ship", "stopped_wall", "stopped_roof",
    "landing", "land_waits", "land_edge", "land_roof", "land_rough", "land_void", "land_ship", "land_pad", "land_built", "land_cables", "land_other",
    "broke_beacon", "broke_built", "broke_cables", "broke_ground", "broke_ship", "broke_other",
})

-- How a ship handles, in tiles and levels a second, chosen by eye.
local SPEED = 6
local CLIMB_SPEED = 0.8
-- Gained each second under a held key, and lost each second once it is let go:
-- from full speed a ship keeps some way on for three seconds.
local GAIN, CLIMB_GAIN = 4, 1
local LOSS, CLIMB_LOSS = 2, 1
local STEP_SECONDS = 0.25
-- Between orders a drive runs on for this long, so a late one shows no stop.
local LOOKAHEAD_SECONDS = 2 * STEP_SECONDS
-- A steady drive is ordered again after at most this.
local CRUISE_SECONDS = 60
-- Levels above the ground a ship may be steered at. It never sits on it. A ship
-- higher over a map of four levels is not drawn whole in its own outside picture
-- (`exterior.fade` in content/capabilities.luau).
local LOWEST, HIGHEST = 1, 6
-- A ship nobody steers hangs in the air this long and then flies on to its berth.
helm.IDLE_SECONDS = 10
local WATCH_SECONDS = 5
local CAMERA = "helm"
local NEAR = 1 / 128 -- Poses keep steps of 1/256.

-- The held direction, seen from the cabin with the bow north.
local DIRECTIONS = tile_steps.STEPS
local SIDES = table.freeze({ DIRECTIONS.north, DIRECTIONS.east, DIRECTIONS.south, DIRECTIONS.west })
-- How far from a ship inside a wide building its outside picture may be taken.
local PICTURE_TILES = 12

-- Why the ship stopped or the hands came off, in the words of the panel.
export type Reason = "ship" | "wall" | "edge" | "power" | "left" | "body" | "screen" | "released" | "landed" | "roof" | "built" | "cables" | "ground" | "other"
-- A tile for the gate to come to rest on, and the quarter turns the ship lies at.
export type Spot = { at: TileAddress, turns: number }

-- Velocities are along the axes of the map below, not of the cabin.
export type Helm = {
    pilot: EntityRef?,
    want_x: number,
    want_y: number,
    want_height: number,
    x: number,
    y: number,
    height: number,
    -- Where the course had the ship when the helm took it, to take over its way.
    from_x: number?,
    from_y: number?,
    -- How long the last order still runs.
    drive_seconds: number,
    -- While the ship slides over the tile it will set down on: when it is there.
    ease_tick: number?,
    -- Set before the warning. The trip supplies the deadline once both
    -- audiences have been told, and owns the descent even without a pilot.
    setting_down: boolean?,
    -- The height a landing began at. A ship that breaks one off climbs back to it.
    climb_to: number?,
    reason: Reason?,
    idle_seconds: number,
    -- While it hangs still: whether it could set down there, or else the first thing
    -- against it and where that is (landing_site.luau).
    site: ("free" | landing_site.Fault)?,
    site_side: landing_site.Side?,
    -- What the panel shows of the way down: levels over the ground, and the whole
    -- seconds until a landing.
    level: number?,
    landing_seconds: number?,
    -- "Set down" was pressed while the ship still glided. It begins at rest.
    waits: boolean?,
    -- The deck on the ship's own map, and what of it is blocked below. The pilot's
    -- picture leaves the ship out and shows these instead.
    deck: { landing_site.Area }?,
    blocked: { landing_site.Area }?,
    ground_level: number?,
    -- Where the ship would stand. While `site` is not known the engine has yet to be
    -- asked about it: the look at the ground is half done.
    pad: berths.Pad?,
    -- Changes every second. The outline pulses with it, as the stripes on the ground
    -- do: a steady one looks like paint.
    beat: boolean?,
}

function helm.read(panel: Handle): Helm?
    local value: Helm? = sim.field.get(panel, helm.FIELD)
    return if value then table.clone(value) else nil
end

local function save(panel: Handle, state: Helm): ()
    sim.field.set({ entity = panel, key = helm.FIELD, value = state })
end

local function tell(body: Handle?, key: string): ()
    if body and body.alive then
        sim.message.send({ recipient = body, message = sim.msg(helm.MESSAGES .. key, {}) })
    end
end

local function round_to(value: number, step: number): number
    return (value / step + 0.5) // 1 * step
end

function helm.view(state: Helm?): { [string]: any }
    if not state then
        return { kind = "helm", steering = false }
    end
    local across, along = state.x, state.y
    return {
        kind = "helm",
        steering = state.pilot ~= nil,
        setting_down = state.ease_tick ~= nil or state.setting_down == true,
        camera = CAMERA,
        speed = round_to(math.sqrt(across * across + along * along), 0.5),
        climbing = if state.want_height > 0 then 1 elseif state.want_height < 0 then -1 else 0,
        reason = state.reason,
        site = state.site,
        site_side = state.site_side,
        level = state.level,
        landing_seconds = if state.setting_down then state.landing_seconds else nil,
        waits = state.waits,
        deck = state.deck,
        blocked = state.blocked,
        ground_level = state.ground_level,
        beat = state.beat,
    }
end

local ACTIONS: { [string]: number } = { climb = 0, descend = 0, level = 0, stop = 0, release = 0, land = 0 }

local function show(panel: Handle, pilot: Handle?, state: Helm): ()
    if pilot then
        ui.update({ viewer = pilot, owner = panel, channel = helm.CHANNEL, view = helm.view(state), actions = ACTIONS })
    end
end

-- So many blocked areas are drawn at most. The words say what is wrong anyway.
local MAX_BLOCKED = 12

-- Notes what a look at the ground found.
local function see(state: Helm, gate: TileAddress, look: landing_site.Look): ()
    state.site = if look.pad then "free" else look.fault or "edge"
    state.site_side = look.side
    state.pad = look.pad
    local blocked = landing_site.areas(look.bad, gate)
    for index = #blocked, MAX_BLOCKED + 1, -1 do
        blocked[index] = nil
    end
    state.blocked = blocked
end

-- Forgets what is known of the ground, a look that is half done included.
local function look_anew(state: Helm): ()
    state.site, state.site_side, state.blocked, state.pad = nil, nil, nil, nil
end

local function wake(panel: Handle, seconds: number): ()
    sim.timer.schedule({ scope = panel, id = helm.TIMER, delay_seconds = seconds, payload = nil })
end

-- One axis of the way toward what is wanted, for one step.
local function ease(now: number, want: number, gain: number, loss: number): number
    local rate = (if want == 0 or now * want < 0 then loss + (if want == 0 then 0 else gain) else gain) * STEP_SECONDS
    if now < want then
        return if now + rate < want then now + rate else want
    end
    return if now - rate > want then now - rate else want
end

type Span = { low: number, high: number }

local function map_extent(pose: ChartPoseRead): (TileAddress?, MapExtent?)
    local ground = pose.base:tile(0, 0)
    return ground, if ground then sim.map_extent(ground) else nil
end

-- Where the corner of the ship's map may be so that the whole hull is over the map
-- below.
local function over_ground(
    hull: berths.Hull,
    deck: berths.Frame,
    pose: ChartPoseRead,
    extent: MapExtent?
): (Span?, Span?)
    if not extent then
        return nil, nil
    end
    local gate = deck.gate
    local corners = {
        { gate.x - hull.half_width, gate.y },
        { gate.x + hull.half_width + 1, gate.y + hull.length },
    }
    local min_x, max_x, min_y, max_y = math.huge, -math.huge, math.huge, -math.huge
    for _, corner in corners do
        local x, y = corner[1], corner[2]
        for _ = 1, (pose.heading / 90 + 0.5) // 1 do
            x, y = -y, x
        end
        min_x, max_x = math.min(min_x, x), math.max(max_x, x)
        min_y, max_y = math.min(min_y, y), math.max(max_y, y)
    end
    return { low = -min_x, high = extent.width - max_x }, { low = -min_y, high = extent.height - max_y }
end

-- The same for a ship that is steered. One that is outside already may only come
-- nearer.
local function bounds(
    hull: berths.Hull,
    deck: berths.Frame,
    pose: ChartPoseRead,
    extent: MapExtent?
): (Span?, Span?)
    local x, y = over_ground(hull, deck, pose, extent)
    if not x or not y then
        return nil, nil
    end
    return { low = math.min(x.low, pose.x), high = math.max(x.high, pose.x) },
        { low = math.min(y.low, pose.y), high = math.max(y.high, pose.y) }
end

-- The timetable takes a ship past the edge of the map, where a pilot would look
-- out at nothing and could only fly back.
local function beyond(hull: berths.Hull, deck: berths.Frame, pose: ChartPoseRead, extent: MapExtent?): boolean
    local x, y = over_ground(hull, deck, pose, extent)
    return x ~= nil and y ~= nil and (
        pose.x < x.low - NEAR or pose.x > x.high + NEAR or pose.y < y.low - NEAR or pose.y > y.high + NEAR
    )
end

-- Seconds until `at` reaches the end of its span at this speed.
local function until_end(at: number, speed: number, span: Span): number
    if speed == 0 then
        return math.huge
    end
    return ((if speed > 0 then span.high else span.low) - at) / speed
end

-- The ship a panel steers now, the pose of its map, and how it lies there.
local function steered(panel: Handle): (berths.Route?, ChartPoseRead?, berths.Frame?)
    local route, flight = berths.route_and_flight(panel)
    if not route or not flight or flight.phase ~= dispatch.HELM then
        return nil, nil, nil
    end
    local deck = berths.deck(route, flight)
    return route, if deck then sim.chart.pose({ guest = deck.gate.instance }) else nil, deck
end

-- Takes the hands off. The ship loses its way by itself.
function helm.let_go(panel: Handle, reason: Reason): ()
    local state = helm.read(panel)
    if not state or not state.pilot then
        return
    end
    local pilot = sim.resolve(state.pilot)
    state.pilot = nil
    state.want_x, state.want_y, state.want_height = 0, 0, 0
    state.reason = reason
    state.idle_seconds = 0
    save(panel, state)
    if pilot then
        sim.control.redirect({ body = pilot })
        -- The outside picture goes with the panel it hangs on.
        ui.close_all({ owner = panel, viewer = pilot, channel = helm.CHANNEL })
        tell(pilot, "off_" .. reason)
    end
    wake(panel, STEP_SECONDS)
end

-- Whether a column is open to the sky at the top of the map. The engine takes no
-- picture in one that is not.
local function open_air(ground: TileAddress, x: number, y: number, top: number): boolean
    local tile = sim.map_tile(ground, x, y, top)
    local state = if tile then sim.tile_state(tile) else nil
    return state ~= nil and state.exposed
end

-- The tile of the ship's map the outside picture rides over: the middle of the ship
-- at rest, and nearer to the side it is flown to. A flight on its timetable passes
-- through whatever stands in its way. The engine takes the picture from the roof
-- then, and where there is open air beside the building only, it is taken there.
local function outside(
    hull: berths.Hull,
    deck: berths.Frame,
    pose: ChartPoseRead,
    ground: TileAddress?,
    extent: MapExtent?,
    want_x: number,
    want_y: number
): TileAddress?
    if not ground or not extent then
        return nil
    end
    local turns = (pose.heading / 90 + 0.5) // 1
    for _ = 1, turns do
        want_x, want_y = want_y, -want_x
    end
    local middle = hull.length // 2
    -- Clear of the cut corners at the bow.
    local across = (want_x * deck.aft_y - want_y * deck.aft_x) * (hull.half_width - 1)
    local along = middle + (want_x * deck.aft_x + want_y * deck.aft_y) * (middle - 2)
    local top = extent.lowest + extent.depth - 1
    for away = 0, PICTURE_TILES do
        for _, way in if away == 0 then { DIRECTIONS.north } else SIDES do
            local over = berths.at(deck, across + way.x * away, along + way.y * away)
            if over then
                local x, y = over.x + 0.5, over.y + 0.5
                for _ = 1, turns do
                    x, y = -y, x
                end
                if open_air(ground, (pose.x + x) // 1, (pose.y + y) // 1, top) then
                    return over
                end
            end
        end
    end
    return nil
end

-- Why nobody can steer from here now, or nil when `pilot` can go on.
local function pilot_player(panel: Handle, pilot: Handle?): (Player?, Reason?)
    local read = if pilot then sim.body.read(pilot) else nil
    local mind = if pilot then pilot.mind else nil
    if not pilot or not read or not read.controllable or not read.animate or not mind then
        return nil, "body"
    end
    local player = mind.player
    if not player then
        return nil, "body"
    elseif not actor_context.adjacent(pilot, panel) then
        return nil, "left"
    elseif not sim.is_powered(panel) then
        return nil, "power"
    end
    return player, nil
end

-- Which panel each unanswered move of a picture is for. A token holds no
-- reference. Losing an entry only waits for the next step's answer.
local next_look = 0
local looks: { [number]: EntityRef } = {}

-- Aims the outside picture, which rides along by itself, and asks whether it is
-- still open. The answer comes to `looked`.
local function look(panel: Handle, player: Player, state: Helm, over: TileAddress?): ()
    if over then
        local flown = state.want_x ~= 0 or state.want_y ~= 0
        next_look += 1
        if
            not sim.camera.move({
                participant = player,
                key = CAMERA,
                over = over,
                -- As long as the ship takes to its full speed, or to rest.
                ease_seconds = SPEED / (if flown then GAIN else LOSS),
                token = next_look,
            })
        then
            looks[next_look] = panel:ref()
        end
    end
end

-- A picture that is gone was closed with the panel, and nobody steers blind.
function helm.looked(ev: CameraMoveDonePayload): ()
    local token = tonumber(ev.token)
    local ref = if token then looks[token] else nil
    if not token or not ref then
        return
    end
    looks[token] = nil
    local panel = sim.resolve(ref)
    if panel and (ev.reason == "unknown_camera" or ev.reason == "custody_lost") then
        helm.let_go(panel, "screen")
    end
end

-- Stops the ship for a landing that begins once it is at rest and the ground has
-- been looked at anew (set_down.luau). Any other order takes that back.
function helm.stop_to_land(panel: Handle): ()
    local state = helm.read(panel)
    if state then
        state.want_x, state.want_y, state.want_height = 0, 0, 0
        state.climb_to = nil
        state.reason = nil
        state.waits = true
        look_anew(state)
        save(panel, state)
        show(panel, if state.pilot then sim.resolve(state.pilot) else nil, state)
        if state.x == 0 and state.y == 0 and state.height == 0 then
            wake(panel, timings.CUE_SECONDS)
        end
    end
end

function helm.waited(panel: Handle): ()
    local state = helm.read(panel)
    if state then
        state.waits = nil
        save(panel, state)
        show(panel, if state.pilot then sim.resolve(state.pilot) else nil, state)
    end
end

-- One look at the pilot and one change of speed.
function helm.step(panel: Handle): ()
    local state = helm.read(panel)
    if not state then
        return
    end
    local route, flight = berths.route_and_flight(panel)
    if not route or not flight or flight.phase ~= dispatch.HELM then
        helm.let_go(panel, "landed")
        sim.field.clear({ entity = panel, key = helm.FIELD })
        return
    end
    local deck = berths.deck(route, flight)
    local guest = if deck then deck.gate.instance else nil
    local pose = if guest then sim.chart.pose({ guest = guest }) else nil
    if not deck or not guest or not pose then
        helm.let_go(panel, "released")
        sim.field.clear({ entity = panel, key = helm.FIELD })
        if flight.descent ~= "down" then
            dispatch.give_back(route, table.clone(flight))
        end
        return
    end
    local hull = berths.hull(flight)
    local pilot = if state.pilot then sim.resolve(state.pilot) else nil
    local ground: TileAddress? = nil
    local extent: MapExtent? = nil
    local extent_read = false
    if state.pilot then
        local player, why = pilot_player(panel, pilot)
        if player then
            ground, extent = map_extent(pose)
            extent_read = true
            look(panel, player, state, outside(hull, deck, pose, ground, extent, state.want_x, state.want_y))
        elseif why then
            helm.let_go(panel, why)
            state = helm.read(panel) or state
            pilot = nil
        end
    end
    local level = round_to(pose.height, 0.5)
    local tick = sim.tick()
    local ticks_per_second = sim.ticks(1)
    local beat = tick // ticks_per_second % 2 == 0
    local news = level ~= state.level or beat ~= state.beat
    state.beat = beat
    state.level = level
    if state.setting_down and flight.land_tick then
        local left = math.max(flight.land_tick - tick, 0)
        local seconds = math.ceil(sim.seconds(left))
        news = news or seconds ~= state.landing_seconds
        state.landing_seconds = seconds
    end
    if news and (state.ease_tick or state.setting_down) then
        save(panel, state)
        show(panel, pilot, state)
    end
    if state.ease_tick then
        if tick > state.ease_tick + ticks_per_second then
            state.ease_tick = nil
            save(panel, state)
        end
        wake(panel, STEP_SECONDS)
        return
    elseif state.setting_down then
        -- A missed refusal callback may release the controls only once the
        -- console has actually called off this descent.
        if flight.descent ~= "down" and not sim.timer.remaining({ scope = route.ground, id = dispatch.TIMER, key = dispatch.BROKE }) then
            helm.break_off(panel, nil)
        end
        wake(panel, STEP_SECONDS)
        return
    end
    local was_x, was_y, was_height, was_reason = state.x, state.y, state.height, state.reason
    if state.from_x and state.from_y then
        -- The way the course had on, no faster than a pilot could.
        local x, y = (pose.x - state.from_x) / STEP_SECONDS, (pose.y - state.from_y) / STEP_SECONDS
        state.x, state.y = math.clamp(x, -SPEED, SPEED), math.clamp(y, -SPEED, SPEED)
        state.from_x, state.from_y = nil, nil
        was_x = math.huge
    end
    if state.climb_to then
        local back = pose.height >= state.climb_to - NEAR
        state.want_height = if back then 0 else 1
        state.climb_to = if back then nil else state.climb_to
    end
    state.x = ease(state.x, state.want_x * SPEED, GAIN, LOSS)
    state.y = ease(state.y, state.want_y * SPEED, GAIN, LOSS)
    state.height = ease(state.height, state.want_height * CLIMB_SPEED, CLIMB_GAIN, CLIMB_LOSS)

    if not extent_read then
        local _, current_extent = map_extent(pose)
        extent = current_extent
    end
    local span_x, span_y = bounds(hull, deck, pose, extent)
    if span_x and span_y then
        if state.x ~= 0 and until_end(pose.x, state.x, span_x) * math.abs(state.x) < NEAR then
            state.x, state.want_x, state.reason = 0, 0, "edge"
        end
        if state.y ~= 0 and until_end(pose.y, state.y, span_y) * math.abs(state.y) < NEAR then
            state.y, state.want_y, state.reason = 0, 0, "edge"
        end
    end
    local levels = { low = math.min(LOWEST, pose.height), high = math.max(HIGHEST, pose.height) }
    if state.height ~= 0 and until_end(pose.height, state.height, levels) * math.abs(state.height) < NEAR then
        state.height, state.want_height = 0, 0
    end

    local moving = state.x ~= 0 or state.y ~= 0 or state.height ~= 0
    local asked = false
    if moving then
        look_anew(state)
    elseif pilot and not state.site then
        -- Once for each rest, and again when the pilot wants to land. Half of the
        -- look in this step, and the engine's half in the next one.
        if state.pad then
            see(state, deck.gate, landing_site.ask(route, flight, state.pad))
        else
            local look = landing_site.walk(route, table.clone(flight))
            state.deck = landing_site.areas(look.deck, deck.gate)
            if look.pad then
                state.pad, state.ground_level = look.pad, look.pad.z
            else
                see(state, deck.gate, look)
            end
        end
        asked = true
    end
    state.drive_seconds -= STEP_SECONDS
    local changed = state.x ~= was_x
        or state.y ~= was_y
        or state.height ~= was_height
        or (moving and state.drive_seconds < STEP_SECONDS)
    local steady = state.x == state.want_x * SPEED
        and state.y == state.want_y * SPEED
        and state.height == state.want_height * CLIMB_SPEED
    if moving and changed then
        local seconds = if steady then CRUISE_SECONDS else LOOKAHEAD_SECONDS
        if span_x and span_y then
            seconds = math.min(seconds, until_end(pose.x, state.x, span_x), until_end(pose.y, state.y, span_y))
        end
        seconds = math.max(math.min(seconds, until_end(pose.height, state.height, levels)), 1 / ticks_per_second)
        state.drive_seconds = seconds
        sim.chart.drive({
            guest = guest,
            seconds = seconds,
            x = pose.x + state.x * seconds,
            y = pose.y + state.y * seconds,
            height = pose.height + state.height * seconds,
            easing = "linear",
        })
    elseif changed then
        sim.chart.place({
            guest = guest,
            base = pose.base,
            x = pose.x,
            y = pose.y,
            heading = pose.heading,
            height = pose.height,
            overlap = "allow",
        })
    end
    if changed then
        -- The crew see the sky slide the other way. The cabin's axes, not the map's.
        local x, y = state.x, state.y
        for _ = 1, (4 - (pose.heading / 90 + 0.5) // 1) % 4 do
            x, y = -y, x
        end
        sim.maps.set_drift({ instance = guest, x = -x, y = -y, ease_seconds = STEP_SECONDS })
    end
    if not state.pilot and not moving then
        state.idle_seconds += STEP_SECONDS
        if state.idle_seconds >= helm.IDLE_SECONDS then
            sim.field.clear({ entity = panel, key = helm.FIELD })
            dispatch.give_back(route, table.clone(flight))
            return
        end
    end
    save(panel, state)
    if changed or asked or news or state.reason ~= was_reason then
        show(panel, pilot, state)
    end
    wake(panel, if state.pad and not state.site then timings.CUE_SECONDS else STEP_SECONDS)
end

function helm.fire(ev: TimerFirePayload): ()
    if ev.scope_entity then
        helm.step(ev.scope_entity)
    end
end

-- Runs at the console that keeps the trip while a ship is borrowed.
function helm.watch(ev: TimerFirePayload): ()
    local route, flight = berths.route_and_flight(ev.scope_entity)
    -- A ship on its way down is landed by the trip's own clock (set_down.luau), even
    -- when its panel is gone.
    if not route or not flight or flight.serial ~= ev.payload.serial or flight.phase ~= dispatch.HELM or flight.descent == "down" then
        return
    end
    local panel = sim.resolve(flight.panel)
    if not panel or not helm.read(panel) then
        dispatch.give_back(route, table.clone(flight))
        return
    end
    helm.keep_watch(route, flight)
end

function helm.keep_watch(route: berths.Route, flight: berths.Flight): ()
    sim.timer.schedule({
        scope = route.ground,
        id = berths.TIMER,
        key = helm.WATCH,
        delay_seconds = WATCH_SECONDS,
        payload = { serial = flight.serial },
    })
end

-- Gives `actor` the helm of a ship in flight. The caller has checked who may.
function helm.take(panel: Handle, route: berths.Route, flight: berths.Flight, actor: Handle): ()
    local state = helm.read(panel)
    local mind = actor.mind
    local player = if mind then mind.player else nil
    local deck = berths.deck(route, flight)
    local pose = if deck then sim.chart.pose({ guest = deck.gate.instance }) else nil
    local over: TileAddress? = nil
    local ground: TileAddress? = nil
    local extent: MapExtent? = nil
    if deck and pose then
        ground, extent = map_extent(pose)
        over = outside(berths.hull(flight), deck, pose, ground, extent, 0, 0)
    end
    if state and state.pilot then
        tell(actor, if state.pilot == actor:ref() then "at_helm" else "taken")
        return
    elseif not sim.is_powered(panel) then
        tell(actor, "off_power")
        return
    elseif not mind or not player or not deck or not pose or not over then
        tell(actor, "not_now")
        return
    elseif flight.phase ~= dispatch.HELM and beyond(berths.hull(flight), deck, pose, extent) then
        tell(actor, "beyond")
        return
    elseif flight.phase ~= dispatch.HELM and not dispatch.borrow(route, flight, actor) then
        tell(actor, "not_now")
        return
    end
    helm.keep_watch(route, flight)
    local taken: Helm = state or {
        want_x = 0,
        want_y = 0,
        want_height = 0,
        x = 0,
        y = 0,
        height = 0,
        from_x = pose.x,
        from_y = pose.y,
        drive_seconds = 0,
        idle_seconds = 0,
    }
    taken.pilot = actor:ref()
    taken.setting_down = flight.descent == "down"
    taken.reason = nil
    taken.idle_seconds = 0
    taken.deck = landing_site.areas(landing_site.deck(route, flight), deck.gate)
    local home = berths.pad(route, flight, "apron")
    taken.ground_level = taken.ground_level or (if home then home.gate.z else 0)
    save(panel, taken)
    ui.open({ viewer = actor, owner = panel, channel = helm.CHANNEL, view = helm.view(taken), actions = ACTIONS })
    sim.camera.open({
        participant = player,
        key = CAMERA,
        over = over,
        -- Its own hull would hide the very ground a pilot has to judge.
        without = deck.gate.instance,
        -- The bow is up in the picture as it is in the cabin.
        turns = (pose.heading / 90 + 0.5) // 1,
        custody_anchor = panel,
        custody_channel = helm.CHANNEL,
    })
    sim.control.redirect({ body = actor, to = panel })
    tell(actor, "taken_up")
    wake(panel, STEP_SECONDS)
end

function helm.direction(ev: ControlDirectionPayload): ()
    local panel = ev.subject
    local state = helm.read(panel)
    if not state or not state.pilot or not ev.body or state.pilot ~= ev.body:ref() then
        return
    elseif not ev.active then
        helm.let_go(panel, "body")
        return
    elseif state.ease_tick or state.setting_down then
        return
    end
    local tile = panel.tile
    local pose = if tile then sim.chart.pose({ guest = tile.instance }) else nil
    if not pose then
        return
    end
    local held = if ev.direction then DIRECTIONS[ev.direction] else nil
    local x, y = if held then held.x else 0, if held then held.y else 0
    for _ = 1, (pose.heading / 90 + 0.5) // 1 do
        x, y = -y, x
    end
    state.want_x, state.want_y = x, y
    if held then
        state.reason = nil
        state.waits = nil
    end
    save(panel, state)
end

function helm.act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local panel = ev.subject
    local state = helm.read(panel)
    if ACTIONS[ev.action] == nil then
        return { replaced = false }
    elseif not state or state.pilot ~= ev.actor:ref() then
        return true
    elseif ev.action == "release" then
        helm.let_go(panel, "released")
        return true
    elseif state.ease_tick or state.setting_down then
        return true
    end
    state.waits = nil
    if not state.site then
        look_anew(state)
    end
    if ev.action == "stop" then
        state.want_x, state.want_y = 0, 0
    end
    state.climb_to = nil
    state.want_height = if ev.action == "climb" then 1 elseif ev.action == "descend" then -1 else 0
    save(panel, state)
    show(panel, ev.actor, state)
    return true
end

local function nearest(value: number): number
    return (value + 0.5) // 1
end

-- The whole tile of the map below nearest to the gate of a steered ship.
function helm.spot(panel: Handle, level: number): Spot?
    local _, pose, deck = steered(panel)
    local ground = if pose then pose.base:tile(0, 0) else nil
    if not pose or not deck or not ground then
        return nil
    end
    local turns = nearest(pose.heading / 90)
    local x, y = deck.gate.x + 0.5, deck.gate.y + 0.5
    for _ = 1, turns do
        x, y = -y, x
    end
    local at = sim.map_tile(ground, (nearest(pose.x) + x) // 1, (nearest(pose.y) + y) // 1, level)
    return if at then { at = at, turns = turns } else nil
end

type Refusal = "not_now" | "moving" | "turned"

-- The pose over `spot`, for a ship that hangs still and already lies that way.
local function goal(
    panel: Handle,
    spot: Spot,
    state: Helm?
): (ChartPoseRead?, MapInstance?, ChartPoseRead?, Refusal?)
    local route, pose, deck = steered(panel)
    if not state or state.ease_tick or state.setting_down or not route or not pose or not deck then
        return nil, nil, nil, "not_now"
    elseif state.x ~= 0 or state.y ~= 0 or state.height ~= 0 or state.from_x then
        return nil, nil, nil, "moving"
    end
    local guest = deck.gate.instance
    local target = sim.chart.landing({
        instance = guest,
        placement = route.placement,
        target = { at = spot.at, turns = spot.turns },
    })
    if not target or target.base ~= pose.base then
        return nil, nil, nil, "not_now"
    elseif target.heading ~= pose.heading then
        return nil, nil, nil, "turned"
    end
    return target, guest, pose, nil
end

local function show_all(panel: Handle, state: Helm): ()
    save(panel, state)
    show(panel, if state.pilot then sim.resolve(state.pilot) else nil, state)
end

-- Slides a ship that hangs in the air sideways over a whole tile, before anything
-- is announced below. What it meets on the way stops it, as in any flight.
function helm.ease(panel: Handle, spot: Spot): Refusal?
    local state = helm.read(panel)
    local target, guest, pose, refusal = goal(panel, spot, state)
    if not target or not guest or not pose or not state then
        return refusal
    elseif target.x == pose.x and target.y == pose.y then
        return nil
    end
    sim.chart.drive({ guest = guest, seconds = timings.EASE_SECONDS, x = target.x, y = target.y })
    state.want_x, state.want_y, state.want_height = 0, 0, 0
    state.ease_tick = sim.tick() + sim.ticks(timings.EASE_SECONDS)
    state.climb_to = nil
    state.reason = nil
    show_all(panel, state)
    return nil
end

-- Whether the ship hangs still exactly over the tile.
function helm.over(panel: Handle, spot: Spot): boolean
    local target, _, pose = goal(panel, spot, helm.read(panel))
    return target ~= nil and pose ~= nil and target.x == pose.x and target.y == pose.y
end

-- Hold the ship over its tile while the trip surveys the pad and cabin.
function helm.set_down(panel: Handle, spot: Spot): Refusal?
    local state = helm.read(panel)
    local target, guest, pose, refusal = goal(panel, spot, state)
    if not target or not guest or not pose or not state then
        return refusal
    elseif target.x ~= pose.x or target.y ~= pose.y then
        return "moving"
    end
    state.want_x, state.want_y, state.want_height = 0, 0, 0
    state.setting_down = true
    state.landing_seconds = nil
    state.climb_to = pose.height
    state.reason = nil
    show_all(panel, state)
    return nil
end

-- True from `set_down` until the ship is off its map or the landing is called off.
function helm.setting_down(panel: Handle): boolean
    local state = helm.read(panel)
    return state ~= nil and state.setting_down == true
end

-- Calls a landing off. The ship climbs back to where it came down from, and
-- whoever steers has it again. With nobody there it goes home as ever.
function helm.break_off(panel: Handle, reason: Reason?): ()
    local state = helm.read(panel)
    if not state or not state.setting_down then
        return
    end
    state.setting_down = nil
    state.landing_seconds = nil
    state.reason = reason
    state.idle_seconds = 0
    show_all(panel, state)
    local route, flight = berths.route_and_flight(panel)
    if route and flight then
        helm.keep_watch(route, flight)
    end
    wake(panel, STEP_SECONDS)
end

-- A flight came to the end of an order, or met something. Any ship's panel says
-- what stopped it. Only a ship somebody steers has an order to give.
function helm.drive_ended(ev: ChartDriveEndedPayload): ()
    local instance = ev.map.instance
    if not instance.alive then
        return
    end
    local page = sim.query.things({
        shape = { instance = instance },
        filter = { prototype = helm.PROTOTYPE },
        order = "oldest",
    })
    if page.cut_short or page.next_cursor then
        return
    end
    local panels = page.rows
    if ev.arrived then
        for _, panel in panels do
            local state = helm.read(panel)
            if state and state.ease_tick then
                state.ease_tick = nil
                show_all(panel, state)
            end
        end
        return
    end
    local met = ev.cells[1]
    local pose = if #panels > 0 then sim.chart.pose({ guest = instance }) else nil
    for _, panel in panels do
        local state = helm.read(panel)
        if state and pose then
            local sank = state.height < 0 and state.x == 0 and state.y == 0
            state.x, state.y, state.height = 0, 0, 0
            state.want_x, state.want_y, state.want_height = 0, 0, 0
            state.ease_tick, state.climb_to = nil, nil
            state.idle_seconds = 0
            local obstacle: Reason = if not met or met.other.instance ~= pose.base then "ship" elseif sank then "roof" else "wall"
            state.reason = obstacle
            save(panel, state)
            local pilot = if state.pilot then sim.resolve(state.pilot) else nil
            show(panel, pilot, state)
            tell(pilot, "stopped_" .. obstacle)
        end
    end
end

return table.freeze(helm)
