-- The ground console owns the service. A route is local to its map instance.
-- The two dock faces share a north-facing gangway or a pair of transfer flanges.
local berths = {}

export type Flight = {
    phase: string,
    turnaround: boolean,
    move_from: number?,
    target: number,
    serial: number,
    panel: EntityRef,
    hold: EntityRef?,
    delivered: number,
    remaining: number,
    reason: string?,
    -- The account key and name of whoever ordered the trip; neither when it
    -- was scheduled.
    sender: string?,
    sender_name: string?,
}

export type Route = {
    ground: Handle,
    upper: Handle,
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

type Interlock = "clear" | "switching" | "blocked" | "missing" | "power" | "stay"

berths.FIELD = "lunatic/tfs:berth_flight"
berths.TIMER = "lunatic/tfs:berth_wake"
local BOLT_REQUEST = "lunatic/tfs:berth/bolt"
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
    if upper == nil then
        return nil
    end
    return { ground = ground, upper = upper, letter = service, placement = placement }
end

-- The service a placement flies on the map of `at`.
function berths.service(at: TileAddress, placement: string): Route?
    local controls = sim.query.entities({ prototype = "berth_console", instance = at.instance, limit = 12 })
    for _, control in controls.entities do
        local letter = control.state
        if letter and PLACEMENTS[letter] == placement then
            return berths.route(control)
        end
    end
    return nil
end

local function relative(anchor: Handle, dx: number, dy: number): TileAddress?
    local at = anchor.tile
    return if at then sim.map_tile(at, at.x + dx, at.y + dy, at.z) else nil
end

local function fixture(anchor: Handle, dx: number, dy: number, prototype: string): Handle?
    local tile = relative(anchor, dx, dy)
    if tile then
        local matches = sim.query.range(tile, 0, { prototype = prototype })
        if #matches == 1 and matches[1].tile == tile then
            return matches[1]
        end
    end
    return nil
end

function berths.dock(route: Route, level: number): Handle
    return if level == 0 then route.ground else route.upper
end

-- The northernmost center tile of the hull docked at this console.
function berths.gate(console: Handle): TileAddress?
    return relative(console, -1, 1)
end

-- The same tile of a hull, found from its own panel.
function berths.bow(panel: Handle): TileAddress?
    return relative(panel, 1, -3)
end

-- Two tiles to port of the panel the courier has its side wall and the liner
-- still has cabin. Both are the ship's own tiles, whatever stands beside it.
function berths.hull(route: Route, flight: Flight): Hull?
    if route.letter == "c" then
        return TANKER
    end
    local panel = sim.resolve(flight.panel)
    local side = if panel then relative(panel, -2, 0) else nil
    if not side then
        return nil
    end
    return if sim.has_component(side, "titanium_wall") then COURIER else LINER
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
    return fixture(berths.dock(route, level), -1, 0, "stationary_tank")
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
    local high = cabin(route.upper)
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
    return {
        phase = if flying then "flying" else "ready",
        turnaround = false,
        target = if low or (flying and panel.state == berths.destination(route, 0)) then 0 else 2,
        serial = 0,
        panel = panel:ref(),
        hold = hold,
        delivered = 0,
        remaining = 0,
    }
end

function berths.level(route: Route, flight: Flight): number?
    local panel = sim.resolve(flight.panel)
    local tile = if panel then panel.tile else nil
    local at = route.ground.tile
    if not panel or not tile or not at or tile.instance ~= at.instance then
        return nil
    end
    if flight.hold then
        local hold = sim.resolve(flight.hold)
        if not hold or not hold.tile or hold.tile ~= relative(panel, 1, -3) then
            return nil
        end
    end
    if tile.z == 1 then
        return 1
    end
    if (tile.z == 0 or tile.z == 2) and relative(berths.dock(route, tile.z), -2, 4) == tile then
        return tile.z
    end
    return nil
end

local function gangway(control: Handle): DoorState?
    local tile = relative(control, -1, 0)
    local door = if tile then sim.door.at(tile) else nil
    if door and door.subject.prototype == "airlock" and door.subject.paint == "public_glass" then
        return door
    end
    return nil
end

local function sleeve(panel: Handle): DoorState?
    local outer = relative(panel, 1, -3)
    local inner = relative(panel, 1, -2)
    local hatch = if outer then sim.door.at(outer) else nil
    local next_cell = if inner then sim.door.at(inner) else nil
    if hatch and next_cell and hatch.subject == next_cell.subject and hatch.subject.prototype == "shuttle_hatch" then
        return hatch
    end
    return nil
end

local function shut(door: DoorState): boolean
    return not door.open and not door.moving
end

local function order(door: DoorState, on: boolean): boolean
    return door.latches.bolted == on or sim.latch.set({
        subject = door.subject,
        request_id = BOLT_REQUEST,
        latch = "bolted",
        on = on,
    }) == nil
end

-- Only a parked panel at its target can release its own two doors. While
-- flying, the cabin and both fixed gangways must stay shut and bolted.
function berths.interlock(route: Route, flight: Flight, level: number): Interlock
    if route.letter ~= "a" and route.letter ~= "b" then
        return "missing"
    end
    local panel = sim.resolve(flight.panel)
    local hatch = if panel then sleeve(panel) else nil
    local endpoint = if level == 1 then flight.target else level
    local glass = gangway(berths.dock(route, endpoint))
    local vacant = gangway(berths.dock(route, 2 - endpoint))
    if not hatch or not glass or not vacant then
        return "missing"
    end
    if not shut(vacant) then
        return "blocked"
    end
    if not vacant.latches.bolted then
        return if vacant.powered and order(vacant, true) then "switching" else "blocked"
    end
    if flight.turnaround then
        if not vacant.powered and glass.powered and hatch.powered then
            return "stay"
        end
        if not vacant.powered or not hatch.powered then
            return "power"
        end
        return if shut(glass) and shut(hatch) and glass.latches.bolted and hatch.latches.bolted
            then "clear"
            else "blocked"
    end
    local lock = level ~= flight.target
    if lock and (not glass.powered or not hatch.powered or (level ~= 1 and not vacant.powered)) then
        -- Loss during the bolt check must not strand the crew at the origin.
        if level ~= 1 and glass.powered and hatch.powered then
            order(glass, false)
            order(hatch, false)
        end
        return "power"
    end
    if lock and (not shut(hatch) or not shut(glass)) then
        return "blocked"
    end
    if hatch.latches.bolted == lock and glass.latches.bolted == lock then
        return "clear"
    end
    if not glass.powered or not hatch.powered or glass.moving or hatch.moving then
        return "blocked"
    end
    -- Orders commit after this handler. Only a new reading can clear the trip.
    return if order(glass, lock) and order(hatch, lock) then "switching" else "blocked"
end

return table.freeze(berths)
