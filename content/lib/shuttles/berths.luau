-- The apron's console keeps the service, and the ship's panel and the other
-- console each point at it. So a route holds wherever the ship is. What is
-- aboard is found by its cell in the ship's own design, and what stands at a
-- berth from that berth's gate and the way the ship lies there.
local areas = require("@lib/areas")
local ship_maps = require("@lib/shuttles/ship_maps")

local berths = {}

-- Where a ship can be: at one of its two berths, at a spot somebody chose on
-- the map of its berths, or on the way.
export type Stop = "apron" | "transit" | "terminal" | "spot"

-- The gate tile of a ship at rest on the map of its berths, and how it lies
-- there: the quarter turns clockwise of its bow from north.
export type Pad = { x: number, y: number, z: number, turns: number }

export type Flight = {
    phase: string,
    move_from: Stop?,
    target: Stop,
    -- Where the ship was last known to be, for when its berths cannot tell.
    at: Stop,
    serial: number,
    panel: EntityRef,
    hold: EntityRef?,
    hatch: EntityRef?,
    -- The terminal's console.
    upper: EntityRef?,
    apron: Pad?,
    terminal: Pad?,
    -- The spot it is bound for or rests at, and what speaks for it there: a spot
    -- has no console.
    spot: Pad?,
    beacon: EntityRef?,
    -- The berth it goes to from a spot, or when the spot will not have it.
    home: Stop?,
    -- How far a landing at a spot has got: over the tile, a beacon on it, down.
    descent: ("ease" | "lay" | "down")?,
    -- Whether the people under this landing have been told.
    warned: boolean,
    -- The landing blast is blowing (blast.luau).
    blowing: boolean?,
    -- Which ship this is (HULLS), settled once when the service starts.
    ship: string,
    -- People have built onto it past the outline it was drawn with.
    grown: boolean?,
    delivered: number,
    -- Why the engine last refused a move, and how often in a row.
    reason: string?,
    tries: number,
    -- How many looks at the doors this launch has had, and whom they crushed.
    seal_looks: number,
    -- How long the ship crosses to the start of its landing, once it has climbed.
    cross_seconds: number?,
    -- Station passenger services count from the first spawn. A deadline belongs
    -- to this leg alone. Staging puts the departures ship at its far berth.
    shift_tick: number?,
    launch_tick: number?,
    land_tick: number?,
    staging: boolean?,
    crushed: { EntityRef },
    -- The account key and name of whoever ordered the trip; neither when it
    -- was scheduled.
    sender: string?,
    sender_name: string?,
}

export type Route = {
    ground: Handle,
    upper: Handle?,
    letter: string,
    placement: string,
}

-- A ship as it lies, or would lie at a berth: the center tile of its bow, and
-- one step from there toward its stern.
export type Frame = {
    read gate: TileAddress,
    read aft_x: number,
    read aft_y: number,
}

-- The outline a ship covers, measured from its gate tile to the stern.
export type Hull = {
    read half_width: number,
    read length: number,
    read marking: string,
    read countdown: string,
    -- Which of the blasts in content/wind_sources.luau fits this hull.
    read blast: string,
    read ship: string,
}

-- The columns a hull covers, on whatever level.
export type Ground = { read west: number, read east: number, read north: number, read south: number }
export type Taken = { read letter: string, read ship: boolean, read ground: Ground }

berths.FIELD = "lunatic/tfs:berth_flight"
berths.TIMER = "lunatic/tfs:berth_wake"
-- On the panel, the terminal's console and a beacon: the console that keeps the
-- trip.
berths.SERVICE = "lunatic/tfs:berth_service"
-- The body that speaks for a spot in the open (set_down.luau).
berths.BEACON = "landing_beacon"
-- Refusals of a move that end by themselves. `occupied` is not: people, loose
-- things and buildings make way (crush.luau), so what is left stays.
local PASSING: { [string]: boolean } = {
    not_ready = true,
    stale_placement = true,
    stale_plan = true,
    reserved = true,
    active_work = true,
    queue_full = true,
    command_depth = true,
}
berths.PASSING = table.freeze(PASSING)
local PLACEMENTS: { [string]: string } = { a = "arrivals", b = "departures", c = "tanker" }
table.freeze(PLACEMENTS)
-- content/regions/{arrival_courier,oil_tanker,departure_liner}.region
local NARROW_MARKING = "lunatic/tfs:landing_marking_narrow"
local WIDE_MARKING = "lunatic/tfs:landing_marking_wide"
local NARROW_COUNTDOWN = "lunatic/tfs:landing_countdown_narrow"
local WIDE_COUNTDOWN = "lunatic/tfs:landing_countdown_wide"
local COURIER: Hull = table.freeze({
    half_width = 3,
    length = 11,
    marking = NARROW_MARKING,
    countdown = NARROW_COUNTDOWN,
    blast = "narrow",
    ship = "courier",
})
local TANKER: Hull = table.freeze({
    half_width = 3,
    length = 11,
    marking = NARROW_MARKING,
    countdown = NARROW_COUNTDOWN,
    blast = "narrow",
    ship = "tanker",
})
local LINER: Hull = table.freeze({
    half_width = 4,
    length = 13,
    marking = WIDE_MARKING,
    countdown = WIDE_COUNTDOWN,
    blast = "wide",
    ship = "liner",
})
local HULLS: { [string]: Hull } = { courier = COURIER, tanker = TANKER, liner = LINER }
table.freeze(HULLS)
-- A small ship built onto past its outline goes by the outline of the largest,
-- which is all the room a flight map has (tools/maps/ship-flight.mjs).
local GROWN: { [string]: Hull } = {}
for ship, hull in HULLS do
    GROWN[ship] = table.freeze({
        half_width = LINER.half_width,
        length = LINER.length,
        marking = LINER.marking,
        countdown = LINER.countdown,
        blast = LINER.blast,
        ship = ship,
    })
end
table.freeze(GROWN)
local PASSENGER: { Hull } = table.freeze({ COURIER, LINER })
local OIL: { Hull } = table.freeze({ TANKER })
local PANEL_ACROSS, PANEL_ALONG = -1, 3
berths.PANEL = table.freeze({ across = PANEL_ACROSS, along = PANEL_ALONG })
local AFT: { [number]: { x: number, y: number } } = {
    [0] = { x = 0, y = 1 },
    { x = -1, y = 0 },
    { x = 0, y = -1 },
    { x = 1, y = 0 },
}
table.freeze(AFT)

-- "apron_a" names the berth and the service it belongs to.
local function split(site: string?): (Stop?, string?)
    if not site then
        return nil, nil
    end
    local letter = string.sub(site, -1)
    if not PLACEMENTS[letter] then
        return nil, nil
    elseif site == "apron_" .. letter then
        return "apron", letter
    elseif site == "terminal_" .. letter then
        return "terminal", letter
    end
    return nil, nil
end

function berths.keeps_trip(console: Handle): boolean
    return split(console.state) == "apron"
end

-- A panel or a console can only operate the service that commissioned it.
-- Read the validated flight in place. Clone it before changing it.
local function read_trip(subject: Handle?): (Route?, Flight?)
    if not subject then
        return nil, nil
    end
    local ground = subject
    if subject.prototype ~= "berth_console" or not berths.keeps_trip(subject) then
        local service: { ground: EntityRef }? = sim.field.get(subject, berths.SERVICE)
        local keeper = if service then sim.resolve(service.ground) else nil
        if not keeper then
            return nil, nil
        end
        ground = keeper
    end
    local _, letter = split(ground.state)
    local placement = if letter then PLACEMENTS[letter] else nil
    if not letter or not placement then
        return nil, nil
    end
    local flight: Flight? = sim.field.get(ground, berths.FIELD)
    if ground ~= subject then
        local ref = subject:ref()
        if not flight or (flight.panel ~= ref and flight.upper ~= ref and flight.beacon ~= ref) then
            return nil, nil
        end
    end
    return {
        ground = ground,
        upper = if flight and flight.upper then sim.resolve(flight.upper) else nil,
        letter = letter,
        placement = placement,
    }, flight
end

berths.route_and_flight = read_trip

function berths.editable_trip(subject: Handle?): (Route?, Flight?)
    local route, flight = read_trip(subject)
    return route, if flight then table.clone(flight) else nil
end

function berths.route(subject: Handle): Route?
    local route = read_trip(subject)
    return route
end

-- Lets the panel and the other console find the trip. The panel also knows by
-- itself when its ship lies away from its berths.
function berths.link(route: Route, flight: Flight): ()
    local service = { ground = route.ground:ref(), away = flight.at == "spot" }
    local panel = sim.resolve(flight.panel)
    for _, subject in { panel, route.upper } :: { Handle } do
        sim.field.set({ entity = subject, key = berths.SERVICE, value = service })
    end
end

function berths.away(panel: Handle): boolean
    local service: { ground: EntityRef, away: boolean }? = sim.field.get(panel, berths.SERVICE)
    return service ~= nil and service.away
end

function berths.set_away(panel: Handle, away: boolean): ()
    sim.field.patch({ entity = panel, key = berths.SERVICE, fields = { away = away } })
end

-- Every console, oldest first. An interrupted survey cannot establish that a
-- trip is unclaimed, a berth is free, or a service is unique.
local function consoles(instance: MapInstance?): { Handle }?
    local page = sim.query.things({
        shape = if instance then { instance = instance } else { world = true },
        filter = { prototype = "berth_console" },
        order = "oldest",
    })
    return if page.next_cursor or page.cut_short then nil else page.rows
end

-- The one console of a berth on this map. Two would each keep a trip.
local function console_at(controls: { Handle }?, site: string): (Handle?, boolean)
    if not controls then
        return nil, false
    end
    local found: Handle? = nil
    for _, control in controls do
        if control.state == site then
            if found then
                return nil, true
            end
            found = control
        end
    end
    return found, true
end

-- The map that has the berth `site`, for a panel whose own trip is lost: the
-- one with a console of that service, else the round's join map.
function berths.home(site: string): (MapInstance?, boolean)
    local _, letter = split(site)
    local controls = consoles(nil)
    if not controls then
        return nil, false
    end
    for _, console in controls do
        local _, served = split(console.state)
        local tile = console.tile
        if tile and served and served == letter then
            return tile.instance, true
        end
    end
    return sim.join_instance(), true
end

-- The service whose berth `site` is, and which of its two.
function berths.landed(at: TileAddress, site: string): (Route?, Flight?, Stop?, boolean)
    local stop = split(site)
    if not stop then
        return nil, nil, nil, true
    end
    local console, surveyed = console_at(consoles(at.instance), site)
    local route, flight = read_trip(console)
    return route, flight, if route then stop else nil, surveyed
end

-- The placement that flies to a site such as "apron_a".
function berths.placement(site: string): string?
    local _, letter = split(site)
    return if letter then PLACEMENTS[letter] else nil
end

-- Where a ship at `stop` goes next.
function berths.onward(flight: Flight, stop: Stop): Stop
    if stop == "spot" then
        return flight.home or "apron"
    end
    return if stop == "apron" then "terminal" else "apron"
end

function berths.dock(route: Route, stop: Stop): Handle?
    return if stop == "apron" then route.ground elseif stop == "terminal" then route.upper else nil
end

-- What speaks for a stop, on its own ground: the berth's console, or the beacon
-- of a spot. A script reaches only the tiles round the thing it runs on.
function berths.voice(route: Route, flight: Flight, stop: Stop): Handle?
    if stop == "spot" then
        return if flight.beacon then sim.resolve(flight.beacon) else nil
    end
    return berths.dock(route, stop)
end

function berths.destination(route: Route, stop: Stop): string
    return stop .. "_" .. route.letter
end

-- Both berths of a service. What people build onto its ship in the air must fit
-- them, or it would never come down.
function berths.ends(letter: string, map: MapInstance): { RegionSite }
    return { { map = map, site = "apron_" .. letter }, { map = map, site = "terminal_" .. letter } }
end

function berths.hull_of(ship: string, grown: boolean?): Hull
    return (if grown then GROWN else HULLS)[ship] or LINER
end

function berths.hull(flight: Flight): Hull
    return berths.hull_of(flight.ship, flight.grown)
end

function berths.frame(gate: TileAddress, turns: number): Frame
    local aft = AFT[turns]
    return { gate = gate, aft_x = aft.x, aft_y = aft.y }
end

-- The quarter turns clockwise from north that a bow makes.
function berths.turns(frame: Frame): number
    for turns, aft in AFT do
        if aft.x == frame.aft_x and aft.y == frame.aft_y then
            return turns
        end
    end
    return 0
end

-- The tile `across` to starboard and `along` toward the stern from the gate.
function berths.at(frame: Frame, across: number, along: number): TileAddress?
    local gate, x, y = frame.gate, frame.aft_x, frame.aft_y
    return sim.map_tile(gate, gate.x + across * y + along * x, gate.y - across * x + along * y, gate.z)
end

-- How a ship lies at this stop, whether or not one is there now.
function berths.pad(route: Route, flight: Flight, stop: Stop): Frame?
    local pad = if stop == "apron" then flight.apron
        elseif stop == "terminal" then flight.terminal
        elseif stop == "spot" then flight.spot
        else nil
    local at = (berths.dock(route, stop) or route.ground).tile
    local gate = if pad and at then sim.map_tile(at, pad.x, pad.y, pad.z) else nil
    if not pad or not gate then
        return nil
    end
    return berths.frame(gate, pad.turns)
end

local function set_pad(flight: Flight, stop: Stop, frame: Frame): ()
    local pad = { x = frame.gate.x, y = frame.gate.y, z = frame.gate.z, turns = berths.turns(frame) }
    if stop == "apron" then
        flight.apron = pad
    elseif stop == "terminal" then
        flight.terminal = pad
    elseif stop == "spot" then
        flight.spot = pad
    end
end

-- A tile of the ship by its place in the drawing: `across` to starboard of the
-- gate, `along` toward the stern, `up` to the roof. Nil where the ship has none.
-- The gate is the reference cell of every design.
function berths.cell(
    instance: MapInstance,
    placement: string,
    across: number,
    along: number,
    up: number?
): TileAddress?
    return sim.maps.region_tile({ instance = instance, placement = placement, x = across, y = along, z = up })
end

local function frame_of(instance: MapInstance, placement: string): Frame?
    local gate, inner = berths.cell(instance, placement, 0, 0), berths.cell(instance, placement, 0, 1)
    return if gate and inner then { gate = gate, aft_x = inner.x - gate.x, aft_y = inner.y - gate.y } else nil
end

-- How the ship of a service lies on this map, or nil when it is not there.
function berths.lies(instance: MapInstance, placement: string): Frame?
    return frame_of(instance, placement)
end

-- The column its gate is over when a ship's map lies at this pose, and how many
-- quarters it is turned. On its own map every ship points north.
function berths.over(deck: Frame, pose: { read x: number, read y: number, read heading: number }): (number, number, number)
    local turns = (pose.heading / 90 + 0.5) // 1 % 4
    local x, y = deck.gate.x + 0.5, deck.gate.y + 0.5
    for _ = 1, turns do
        x, y = -y, x
    end
    return (pose.x + x) // 1, (pose.y + y) // 1, turns
end

-- The map the ship is on, by whichever of its own fixtures is left, or in the air
-- by its flight map.
function berths.aboard(route: Route, flight: Flight): MapInstance?
    for _, ref in { flight.panel, flight.hold, flight.hatch } :: { EntityRef } do
        local thing = sim.resolve(ref)
        local tile = if thing then thing.tile else nil
        if tile then
            return tile.instance
        end
    end
    local at = route.ground.tile
    local sky = if flight.at == "transit" then ship_maps.of(route.letter) else nil
    return sky or (if at then at.instance else nil)
end

-- How the ship lies now, wherever it is.
function berths.deck(route: Route, flight: Flight): Frame?
    local instance = berths.aboard(route, flight)
    return if instance then frame_of(instance, route.placement) else nil
end

-- Whether people have built onto the ship past the outline it was drawn with.
function berths.outgrown(instance: MapInstance, placement: string, hull: Hull): boolean
    for along = 0, LINER.length - 1 do
        for across = -LINER.half_width, LINER.half_width do
            if along < hull.length and across >= -hull.half_width and across <= hull.half_width then
                continue
            end
            for up = 0, 1 do
                if berths.cell(instance, placement, across, along, up) then
                    return true
                end
            end
        end
    end
    return false
end

-- Looks whether the ship is still as it was drawn, and keeps the answer. What
-- was built onto it stays with it, so a grown ship is not looked at again.
function berths.measure(route: Route, flight: Flight): ()
    local instance = berths.aboard(route, flight)
    if flight.grown or not instance or not berths.outgrown(instance, route.placement, berths.hull(flight)) then
        return
    end
    flight.grown = true
    sim.field.patch({ entity = route.ground, key = berths.FIELD, fields = { grown = true } })
end

local function fixture(tile: TileAddress?, prototype: string): (Handle?, boolean)
    if tile then
        local matches = sim.query.things({
            center = tile,
            shape = { circle = { radius = 0 } },
            filter = { placement = "placed", prototype = prototype },
            limit = 2,
        })
        if #matches.rows == 2 then
            return nil, true
        elseif matches.cut_short or matches.next_cursor then
            return nil, false
        elseif #matches.rows == 1 and matches.rows[1].tile == tile then
            return matches.rows[1], true
        end
    end
    return nil, true
end

-- A search of `reach` tiles round the middle covers the whole outline.
function berths.middle(hull: Hull, frame: Frame): TileAddress?
    return berths.at(frame, 0, hull.length // 2)
end

function berths.reach(hull: Hull): number
    return hull.half_width + hull.length // 2
end

-- One circle per level. Tile order puts the deck before the roof on this map.
-- Nil means the crew list is incomplete.
function berths.nearby_bodies(hull: Hull, center: TileAddress, extra_tiles: number?): { Handle }?
    local roof = sim.map_tile(center, center.x, center.y, center.z + 1)
    local page = sim.query.things({
        centers = if roof then { center, roof } else { center },
        merge = true,
        shape = { circle = { radius = berths.reach(hull) + (extra_tiles or 0) } },
        filter = { placement = "placed", kind = "body" },
    })
    return if page.cut_short or page.next_cursor then nil else page.rows
end

-- How far a tile is to starboard of the gate and toward the stern, or nil when
-- it is outside the outline or on another map. Any level counts.
local function within(hull: Hull, frame: Frame, at: TileAddress): (number?, number?)
    local gate, x, y = frame.gate, frame.aft_x, frame.aft_y
    local dx, dy = at.x - gate.x, at.y - gate.y
    local across, along = dx * y - dy * x, dx * x + dy * y
    if
        at.instance ~= gate.instance
        or across < -hull.half_width
        or across > hull.half_width
        or along < 0
        or along >= hull.length
    then
        return nil, nil
    end
    return across, along
end

-- A physical cell of this placement, excluding holes inside its outline.
function berths.owns(placement: string, hull: Hull, frame: Frame, at: TileAddress): boolean
    local across, along = within(hull, frame, at)
    local up = at.z - frame.gate.z
    return across ~= nil and along ~= nil and (up == 0 or up == 1)
        and berths.cell(at.instance, placement, across, along, up) == at
end

function berths.under(hull: Hull, frame: Frame, at: TileAddress): boolean
    return at.z == frame.gate.z and within(hull, frame, at) ~= nil
end

-- The same on either of the ship's two levels: its deck and its roof.
function berths.under_either(hull: Hull, frame: Frame, at: TileAddress): boolean
    local up = at.z - frame.gate.z
    return (up == 0 or up == 1) and within(hull, frame, at) ~= nil
end

-- Where a tile of the ship is after a move, or nil for a tile that stayed.
function berths.carry(hull: Hull, from: Frame, to: Frame, at: TileAddress): TileAddress?
    local up = at.z - from.gate.z
    local across, along = within(hull, from, at)
    if not across or not along or up < 0 or up > 1 then
        return nil
    end
    local floor = berths.at(to, across, along)
    return if floor and up == 1 then sim.map_tile(floor, floor.x, floor.y, floor.z + 1) else floor
end

-- The last result distinguishes a missing trip from an incomplete survey.
function berths.serving(instance: MapInstance, placement: string): (Route?, Flight?, boolean)
    local controls = consoles(instance)
    if not controls then
        return nil, nil, false
    end
    for _, console in controls do
        if berths.keeps_trip(console) then
            local route, flight = read_trip(console)
            if route and route.placement == placement then
                return route, flight, true
            end
        end
    end
    return nil, nil, true
end

-- The trip of the ship that is coming down on the map of `at`. What it pushes
-- away is told just before or just after the trip hears that it is down. What a
-- launch meets is on the ship's own map, which has no console.
function berths.landing(at: TileAddress, placement: string): (Route?, Flight?)
    local route, flight = berths.serving(at.instance, placement)
    if flight and (flight.move_from == "transit" or flight.at == flight.target) then
        return route, flight
    end
    return nil, nil
end

function berths.tank(route: Route, flight: Flight, stop: Stop): (Handle?, boolean)
    local pad = berths.pad(route, flight, stop)
    return fixture(if pad then berths.at(pad, 0, -1) else nil, "stationary_tank")
end

-- A console stands to starboard of its gate fixture, a gangway door or a tank,
-- and outside the hull. Which side that is tells how a ship lies here.
local function survey(console: Handle): (Frame?, boolean)
    local at = console.tile
    local found: Frame? = nil
    if not at then
        return nil, true
    end
    for _, aft in AFT do
        local beside = sim.map_tile(at, at.x - aft.y, at.y + aft.x, at.z)
        if not beside then
            continue
        end
        local door = sim.door.at(beside)
        if not door or door.subject.prototype ~= "airlock" then
            local tank, surveyed = fixture(beside, "stationary_tank")
            if not surveyed then
                return nil, false
            elseif not tank then
                continue
            end
        end
        local gate = sim.map_tile(at, beside.x + aft.x, beside.y + aft.y, at.z)
        if found or not gate then
            return nil, true
        end
        found = { gate = gate, aft_x = aft.x, aft_y = aft.y }
    end
    return found, true
end

-- The largest ship a berth of this service may be given.
local function largest(letter: string): Hull
    local found: Hull? = nil
    for _, hull in if letter == "c" then OIL else PASSENGER do
        if not found or hull.half_width * hull.length > found.half_width * found.length then
            found = hull
        end
    end
    return found or LINER
end

berths.largest = largest

function berths.ground_of(hull: Hull, frame: Frame): Ground
    local gate, x, y = frame.gate, frame.aft_x, frame.aft_y
    local stern_x, stern_y = gate.x + (hull.length - 1) * x, gate.y + (hull.length - 1) * y
    local side_x, side_y = hull.half_width * math.abs(y), hull.half_width * math.abs(x)
    return {
        west = math.min(gate.x, stern_x) - side_x,
        east = math.max(gate.x, stern_x) + side_x,
        north = math.min(gate.y, stern_y) - side_y,
        south = math.max(gate.y, stern_y) + side_y,
    }
end

function berths.meet(one: Ground, other: Ground): boolean
    return one.west <= other.east and other.west <= one.east and one.north <= other.south and other.north <= one.south
end

-- What is taken on this map: every berth of every service, whether or not a ship
-- is there, and every ship that lies somewhere, by the letter of its service.
function berths.taken(instance: MapInstance): { Taken }?
    local controls = consoles(instance)
    if not controls then
        return nil
    end
    local found: { Taken } = {}
    for _, console in controls do
        if berths.keeps_trip(console) then
            local route, flight = read_trip(console)
            if route then
                local pads: { Frame } = {}
                if flight then
                    pads = { berths.pad(route, flight, "apron"), berths.pad(route, flight, "terminal") } :: { Frame }
                else
                    local pad, surveyed = survey(route.ground)
                    if not surveyed then
                        return nil
                    elseif pad then
                        pads[1] = pad
                    end
                end
                for _, pad in pads do
                    found[#found + 1] = {
                        letter = route.letter,
                        ship = false,
                        ground = berths.ground_of(largest(route.letter), pad),
                    }
                end
                local lies = if flight and flight.at ~= "transit" then berths.pad(route, flight, flight.at) else nil
                if flight and lies then
                    found[#found + 1] = {
                        letter = route.letter,
                        ship = true,
                        ground = berths.ground_of(berths.hull(flight), lies),
                    }
                end
            end
        end
    end
    return found
end

-- The service whose ship lies on a berth of `route`, where it keeps others out.
function berths.squatter(route: Route): (string?, boolean)
    local at = route.ground.tile
    local all = if at then berths.taken(at.instance) else nil
    if not all then
        return nil, false
    end
    for _, pad in all do
        if not pad.ship and pad.letter == route.letter then
            for _, other in all do
                if other.ship and other.letter ~= route.letter and berths.meet(pad.ground, other.ground) then
                    return other.letter, true
                end
            end
        end
    end
    return nil, true
end

-- Whether a ship lying like this has the console at its side.
local function meets(console: Handle?, deck: Frame): boolean
    local beside = if console then berths.at(deck, 1, -1) else nil
    return console ~= nil and beside ~= nil and console.tile == beside
end

-- Which ship has its panel here, by the area its design carries on that tile
-- (content/regions/). What people build onto a ship cannot change it.
local function ship_at(panel: TileAddress, letter: string): Hull?
    local covering = areas.at(panel)
    for _, hull in if letter == "c" then OIL else PASSENGER do
        local wanted_tag = "ship_" .. hull.ship
        for _, area in covering do
            if area.fields.hull == hull.ship or table.find(area.tags, wanted_tag) ~= nil then
                return hull
            end
        end
    end
    return nil
end

-- The ship that flies this service, if it lies on this map, and its panel.
local function find_ship(instance: MapInstance, route: Route): (Hull?, Handle?, boolean)
    local at = berths.cell(instance, route.placement, PANEL_ACROSS, PANEL_ALONG)
    local panel, surveyed = fixture(at, "flight_panel")
    local hull = if at and panel then ship_at(at, route.letter) else nil
    return hull, if hull then panel else nil, surveyed
end

-- Whether the service of `console` has its ship on this map and no console at
-- its side: then none of its consoles can ever start a trip.
function berths.unattended(console: Handle): boolean
    local at = console.tile
    local _, letter = split(console.state)
    local placement = if letter then PLACEMENTS[letter] else nil
    if not at or not letter or not placement then
        return false
    end
    local route: Route = { ground = console, letter = letter, placement = placement }
    local ship = find_ship(at.instance, route)
    local deck = if ship then frame_of(at.instance, placement) else nil
    if not deck then
        return false
    end
    local controls = consoles(at.instance)
    if not controls then
        return false
    end
    for _, other in controls do
        local _, served = split(other.state)
        if served == letter and meets(other, deck) then
            return false
        end
    end
    return true
end

-- The ship this panel is built into and the berth it is bound for, found without
-- its trip.
function berths.ship_of(panel: Handle): (Hull?, string?, string?)
    local at, site = panel.tile, panel.state
    local _, letter = split(site)
    if at and site and letter then
        local hull = ship_at(at, letter)
        if hull and berths.cell(at.instance, PLACEMENTS[letter], PANEL_ACROSS, PANEL_ALONG) == at then
            return hull, letter, site
        end
    end
    return nil, nil, nil
end

function berths.panel_of(instance: MapInstance, placement: string): (Handle?, boolean)
    return fixture(berths.cell(instance, placement, PANEL_ACROSS, PANEL_ALONG), "flight_panel")
end

-- A passenger check can reuse the console list that established its apron.
local function commission(route: Route, controls: { Handle }?): (Flight?, boolean)
    local at = route.ground.tile
    if not at then
        return nil, true
    end
    local ship, panel, identified = find_ship(at.instance, route)
    local deck = if ship then frame_of(at.instance, route.placement) else nil
    if not ship or not panel or not deck then
        return nil, identified
    end
    local hold: Handle? = nil
    if ship == TANKER then
        local tank, surveyed = fixture(deck.gate, "shuttle_hold")
        if not tank then
            return nil, surveyed
        end
        hold = tank
    end
    local hatch = sim.door.at(deck.gate)
    local upper, surveyed = console_at(controls or consoles(at.instance), berths.destination(route, "terminal"))
    if not surveyed then
        return nil, false
    end
    local stop: Stop? = if meets(route.ground, deck)
        then "apron"
        elseif meets(upper, deck) then "terminal"
        else nil
    if not stop then
        return nil, true
    end
    local flight: Flight = {
        phase = "ready",
        target = stop,
        at = stop,
        serial = 0,
        panel = panel:ref(),
        hold = if hold then hold:ref() else nil,
        hatch = if hatch then hatch.subject:ref() else nil,
        upper = if upper then upper:ref() else nil,
        ship = ship.ship,
        delivered = 0,
        tries = 0,
        seal_looks = 0,
        crushed = {},
        warned = false,
    }
    for _, berth in { "apron", "terminal" } :: { Stop } do
        local console = if berth == "apron" then route.ground else upper
        local pad = if berth == stop then deck else nil
        if not pad and console then
            local found, complete = survey(console)
            if not complete then
                return nil, false
            end
            pad = found
        end
        if pad then
            set_pad(flight, berth, pad)
        end
    end
    return flight, true
end

-- Read the actual placement, including a map saved after a previous trip.
-- A false second result asks the console to try again.
function berths.commission(route: Route): (Flight?, boolean)
    return commission(route, nil)
end

-- Before admitting passengers, verify a unique console and a gangway at both
-- ends. Commissioning reads the occupied pad from the ship, so check that door
-- against the observed bow as well. Nothing is installed by this query.
function berths.passenger_service(instance: MapInstance, placement: string): (Route?, Flight?, boolean)
    local controls = consoles(instance)
    if not controls then
        return nil, nil, false
    end
    local ground: Handle? = nil
    for letter, service in PLACEMENTS do
        if service == placement and letter ~= "c" then
            ground = console_at(controls, "apron_" .. letter)
            break
        end
    end
    local route, kept = read_trip(ground)
    if not route then
        return nil, nil, true
    end
    local flight, commissioned = commission(route, controls)
    if not flight or not flight.apron or not flight.terminal or not flight.upper then
        return nil, nil, commissioned
    end
    route.upper = sim.resolve(flight.upper)
    local berth = berths.dock(route, flight.at)
    if not berth then
        return nil, nil, true
    end
    local door, surveyed = survey(berth)
    if not door then
        return nil, nil, surveyed
    end
    local bow = berths.pad(route, flight, flight.at)
    if not bow or door.gate ~= bow.gate or berths.turns(door) ~= berths.turns(bow) then
        return nil, nil, true
    end
    flight.serial = if kept then kept.serial else 0
    return route, flight, true
end

-- Only a completed survey can rule out a scheduled service.
function berths.scheduled_service(instance: MapInstance, placement: string): boolean?
    local route, _, surveyed = berths.passenger_service(instance, placement)
    return if surveyed then route ~= nil else nil
end

-- A ship that has come down shows how its berth lies.
function berths.learn(route: Route, flight: Flight, stop: Stop): ()
    local deck = berths.deck(route, flight)
    if deck then
        set_pad(flight, stop, deck)
    end
end

-- Where the ship really is, by the tile its bow stands on.
function berths.stop(route: Route, flight: Flight): Stop
    local deck = berths.deck(route, flight)
    if not deck then
        return flight.at
    end
    local apron, terminal = berths.pad(route, flight, "apron"), berths.pad(route, flight, "terminal")
    local spot = berths.pad(route, flight, "spot")
    if apron and apron.gate == deck.gate then
        return "apron"
    elseif terminal and terminal.gate == deck.gate then
        return "terminal"
    elseif spot and spot.gate == deck.gate then
        return "spot"
    end
    return if apron and terminal then "transit" else flight.at
end

return table.freeze(berths)
