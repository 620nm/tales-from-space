-- A receipt belongs to one issued move or pump stroke and one trip revision.
-- RequestId cannot be stored in a field. Retain only unanswered commands.
local berths = require("@lib/shuttles/berths")
local cargo = require("@lib/shuttles/cargo")

local receipts = {}
type Route = berths.Route
type Flight = berths.Flight
type Attempt = {
    -- The console that keeps the trip, or the panel that took it over.
    ground: EntityRef,
    rescue: boolean?,
    -- How the ship lay when it was asked to move.
    lay: berths.Frame?,
    serial: number,
    request: RequestId?,
    tank: EntityRef?,
}

local attempts: { Attempt } = {}
local MAX_ATTEMPTS = 32

function receipts.clear(ground: Handle): ()
    local ref = ground:ref()
    for index = #attempts, 1, -1 do
        local entry = attempts[index]
        if entry.ground == ref or not sim.resolve(entry.ground) then
            table.remove(attempts, index)
        end
    end
end

-- The oldest answer is given up for a new one. Its trip goes on by its timer.
local function expect(entry: Attempt): ()
    if #attempts >= MAX_ATTEMPTS then
        table.remove(attempts, 1)
    end
    attempts[#attempts + 1] = entry
end

function receipts.expect_move(route: Route, flight: Flight, request: RequestId, lay: berths.Frame?): ()
    expect({ ground = route.ground:ref(), serial = flight.serial, request = request, lay = lay })
end

function receipts.expect_stroke(route: Route, flight: Flight, tank: Handle): ()
    expect({ ground = route.ground:ref(), serial = flight.serial, tank = tank:ref() })
end

function receipts.expect_rescue(panel: Handle, request: RequestId): ()
    expect({ ground = panel:ref(), serial = 0, request = request, rescue = true })
end

-- The panel whose own order this answers.
function receipts.rescued(ev: MapsMoveRegionDonePayload): Handle?
    for index, entry in attempts do
        if entry.rescue and entry.request == ev.request then
            table.remove(attempts, index)
            return sim.resolve(entry.ground)
        end
    end
    return nil
end

local function resume(entry: Attempt): (Route?, Flight?)
    local ground = sim.resolve(entry.ground)
    local route = if ground then berths.route(ground) else nil
    local flight = if route then berths.flight(route) else nil
    if flight and flight.serial == entry.serial then
        return route, flight
    end
    return nil, nil
end

function receipts.moved(ev: MapsMoveRegionDonePayload): (Route?, Flight?, berths.Frame?)
    for index, entry in attempts do
        if entry.request ~= ev.request then
            continue
        end
        table.remove(attempts, index)
        local route, flight = resume(entry)
        return route, flight, entry.lay
    end
    return nil, nil, nil
end

function receipts.transferred(ev: MatterTransferDonePayload): (Route?, Flight?, number?)
    for index, entry in attempts do
        if not entry.tank then
            continue
        end
        local route, flight = resume(entry)
        local tank = sim.resolve(entry.tank)
        local hold = if flight and flight.hold then sim.resolve(flight.hold) else nil
        if not route or not flight or not tank or not hold then
            continue
        end
        local loading = flight.phase == "loading"
        local liters = cargo.receipt(ev, hold, tank, loading, flight.serial)
        if not liters then
            continue
        end
        table.remove(attempts, index)
        return route, flight, liters
    end
    return nil, nil, nil
end

return table.freeze(receipts)
