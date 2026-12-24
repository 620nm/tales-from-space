-- The ground console owns the service. A route is local to its map instance.
-- The two dock faces share a north-facing gangway or a pair of transfer flanges.
local berths = {}

export type Flight = {
    phase: string,
    move_from: number?,
    target: number,
    -- Where the ship was last known to be, for when its panel is gone.
    at: number,
    serial: number,
    panel: EntityRef,
    hold: EntityRef?,
    -- Which ship this is (HULLS), settled once when the service starts.
    ship: string,
    delivered: number,
    -- Why the engine last refused a move, and how often in a row.
    reason: string?,
    tries: number,
    -- What is left of the doors' time to shut. `swept` once it has run out.
    grace_seconds: number,
    swept: boolean,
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

-- The outline a ship covers, measured from its gate tile southward.
export type Hull = {
    read half_width: number,
    read length: number,
    read marking: string,
    -- Which of the blasts in content/wind_sources.luau fits this hull.
    read blast: string,
    read ship: string,
}

berths.FIELD = "lunatic/tfs:berth_flight"
berths.TIMER = "lunatic/tfs:berth_wake"
local PLACEMENTS: { [string]: string } = { a = "arrivals", b = "departures", c = "tanker" }
table.freeze(PLACEMENTS)
-- content/regions/{arrival_courier,oil_tanker,departure_liner}.region
local NARROW_MARKING = "lunatic/tfs:landing_marking_narrow"
local WIDE_MARKING = "lunatic/tfs:landing_marking_wide"
local COURIER: Hull = table.freeze({
    half_width = 3,
    length = 11,
    marking = NARROW_MARKING,
    blast = "narrow",
    ship = "courier",
})
local TANKER: Hull = table.freeze({
    half_width = 3,
    length = 11,
    marking = NARROW_MARKING,
    blast = "narrow",
    ship = "tanker",
})
local LINER: Hull = table.freeze({
    half_width = 4,
    length = 13,
    marking = WIDE_MARKING,
    blast = "wide",
    ship = "liner",
})
local HULLS: { [string]: Hull } = { courier = COURIER, tanker = TANKER, liner = LINER }
table.freeze(HULLS)

function berths.flight(route: Route): Flight?
    local value: Flight? = sim.field.get(route.ground, berths.FIELD)
    return if value then table.clone(value) else nil
end

-- A moving panel can only operate the service that commissioned it.
function berths.route(subject: Handle): Route?
    local at = subject.tile
    if not at then
        return nil
    end
    local controls = sim.query.entities({ prototype = "berth_console", instance = at.instance, limit = 12 })
    if controls.next_cursor ~= nil then
        return nil
    end
    local letter = subject.state
    if subject.prototype == "flight_panel" then
        letter = nil
        local panel = subject:ref()
        for _, control in controls.entities do
            local flight: Flight? = sim.field.get(control, berths.FIELD)
            if flight and flight.panel == panel then
                if letter then
                    return nil
                end
                letter = control.state
            end
        end
    elseif subject.prototype ~= "berth_console" then
        return nil
    end
    if letter == nil then
        return nil
    end
    local service = letter
    local placement = PLACEMENTS[service]
    if not placement then
        return nil
    end
    local ground: Handle? = nil
    local upper: Handle? = nil
    for _, control in controls.entities do
        if control.state == service then
            local tile = control.tile
            if tile and tile.z == 0 and not ground then
                ground = control
            elseif tile and tile.z == 2 and not upper then
                upper = control
            else
                return nil
            end
        end
    end
    if ground == nil then
        return nil
    end
    return { ground = ground, upper = upper, letter = service, placement = placement }
end

-- The service whose ship came down on `site`, and the console it stands at.
function berths.landed(at: TileAddress, site: string): (Route?, Handle?)
    local letter = string.sub(site, -1)
    local controls = sim.query.entities({ prototype = "berth_console", instance = at.instance, limit = 12 })
    for _, control in controls.entities do
        if control.state == letter then
            local route = berths.route(control)
            for _, level in { 0, 2 } do
                if route and berths.destination(route, level) == site then
                    return route, berths.dock(route, level)
                end
            end
            return nil, nil
        end
    end
    return nil, nil
end

-- The placement that flies to a site such as "apron_a".
function berths.placement(site: string): string?
    return PLACEMENTS[string.sub(site, -1)]
end

function berths.relative(anchor: Handle, dx: number, dy: number): TileAddress?
    local at = anchor.tile
    return if at then sim.map_tile(at, at.x + dx, at.y + dy, at.z) else nil
end

local function fixture(anchor: Handle, dx: number, dy: number, prototype: string): Handle?
    local tile = berths.relative(anchor, dx, dy)
    if tile then
        local matches = sim.query.range(tile, 0, { prototype = prototype })
        if #matches == 1 and matches[1].tile == tile then
            return matches[1]
        end
    end
    return nil
end

function berths.dock(route: Route, level: number): Handle?
    return if level == 0 then route.ground else route.upper
end

-- The northernmost center tile of the hull docked at this console.
function berths.gate(console: Handle): TileAddress?
    return berths.relative(console, -1, 1)
end

-- The same tile of a hull, found from its own panel.
function berths.bow(panel: Handle): TileAddress?
    return berths.relative(panel, 1, -3)
end

function berths.hull(flight: Flight): Hull
    return HULLS[flight.ship] or LINER
end

-- Two tiles to port of the panel the courier has its side wall and the liner
-- still has cabin. Both are the ship's own tiles, whatever stands beside it.
local function name(route: Route, panel: Handle): string
    if route.letter == "c" then
        return TANKER.ship
    end
    local side = berths.relative(panel, -2, 0)
    return if side and sim.has_component(side, "titanium_wall") then COURIER.ship else LINER.ship
end

-- A search of `reach` tiles round the middle covers the whole outline.
function berths.middle(hull: Hull, gate: TileAddress): TileAddress?
    return sim.map_tile(gate, gate.x, gate.y + hull.length // 2, gate.z)
end

function berths.reach(hull: Hull): number
    return hull.half_width + hull.length // 2
end

function berths.under(hull: Hull, gate: TileAddress, at: TileAddress): boolean
    local dx, dy = at.x - gate.x, at.y - gate.y
    return at.z == gate.z and dx >= -hull.half_width and dx <= hull.half_width and dy >= 0 and dy < hull.length
end

function berths.tank(route: Route, level: number): Handle?
    local dock = berths.dock(route, level)
    return if dock then fixture(dock, -1, 0, "stationary_tank") else nil
end

local function cabin(control: Handle): Handle?
    return fixture(control, -2, 4, "flight_panel")
end

function berths.destination(route: Route, level: number): string
    return (if level == 0 then "apron_" else "terminal_") .. route.letter
end

-- The track in content/regions/motions.ron that flies to `level`.
function berths.track(route: Route, level: number): string
    return route.letter .. (if level == 0 then "_down" else "_up")
end

-- A live export retains the destination on the panel even between docks.
local function in_transit(route: Route): Handle?
    local at = route.ground.tile
    if not at then
        return nil
    end
    local panels = sim.query.entities({ prototype = "flight_panel", instance = at.instance, limit = 12 })
    if panels.next_cursor ~= nil then
        return nil
    end
    local found: Handle? = nil
    for _, panel in panels.entities do
        local tile = panel.tile
        if tile and tile.z == 1
            and (panel.state == berths.destination(route, 0) or panel.state == berths.destination(route, 2))
        then
            if found then
                return nil
            end
            found = panel
        end
    end
    return found
end

-- Read actual placement, including a map saved after a previous trip.
function berths.commission(route: Route): Flight?
    local low = cabin(route.ground)
    local high = if route.upper then cabin(route.upper) else nil
    local panel = low or high or in_transit(route)
    if not panel or (low and high) then
        return nil
    end
    local hold: EntityRef? = nil
    if route.letter == "c" then
        local flange = fixture(panel, 1, -3, "shuttle_hold")
        if not flange then
            return nil
        end
        hold = flange:ref()
    end
    local flying = not low and not high
    local target = if low or (flying and panel.state == berths.destination(route, 0)) then 0 else 2
    return {
        phase = if flying then "flying" else "ready",
        target = target,
        at = if flying then 1 else target,
        serial = 0,
        panel = panel:ref(),
        hold = hold,
        ship = name(route, panel),
        delivered = 0,
        tries = 0,
        grace_seconds = 0,
        swept = false,
    }
end

-- 0 at the surface, 1 in the air, 2 at the upper terminal.
function berths.level(route: Route, flight: Flight): number
    local panel = sim.resolve(flight.panel)
    local tile = if panel then panel.tile else nil
    local at = route.ground.tile
    if tile and at and tile.instance == at.instance and tile.z >= 0 and tile.z <= 2 then
        return tile.z
    end
    return flight.at
end

return table.freeze(berths)
