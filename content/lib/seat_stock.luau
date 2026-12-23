-- What a new holder arrives with in its seats: each thing is minted on the
-- holder's tile and seated within that tick (items/gear/hea_helmet.luau's
-- first cell, fixtures/suit_storage_unit.luau's stocked variant).
local seat_stock = {}

-- The `token` of the seating transfer, so a holder's `entity.transfer.done`
-- can tell stock from a hand's work.
seat_stock.TOKEN = "lunatic/tfs:seat_stock"
seat_stock.TIMER = "lunatic/tfs:seat_stock"
local SETTLE_SECONDS = 0.05

type PendingStock = { holder: Handle, seat: string }

-- By serial, the spawn token's and the timer payload's; a lost entry leaves
-- the thing on the deck.
local pending: { [number]: PendingStock } = {}
local next_serial = 0

-- The tile `entity` is on, through whoever or whatever holds it.
function seat_stock.site_of(entity: Handle): TileAddress?
    local at: Handle? = entity
    for _ = 1, 8 do
        if at == nil then
            return nil
        end
        if at.tile ~= nil then
            return at.tile
        end
        at = sim.custody.holder(at)
    end
    return nil
end

-- Stocks `holder`'s empty `seat` with a new `definition`; call it from the
-- holder's own `entity.initialize.done`, where a script may mint with nobody
-- acting. A holder that is on no tile yet arrives empty.
function seat_stock.fill(holder: Handle, seat: string, definition: string): ()
    local at = seat_stock.site_of(holder)
    if at == nil or sim.seat.contents(holder, seat)[1] ~= nil then
        return
    end
    next_serial += 1
    pending[next_serial] = { holder = holder, seat = seat }
    sim.entity.spawn({
        definition = definition,
        at = at,
        token = seat_stock.TOKEN .. ":" .. next_serial,
    })
end

-- A map that is still settling refuses a seating, so it waits a moment on the
-- new thing's own timer.
function seat_stock.on_spawned(ev: EntitySpawnDonePayload): ()
    if type(ev.token) ~= "string" then
        return
    end
    local digits: string? = string.match(ev.token, "^" .. seat_stock.TOKEN .. ":(%d+)$")
    local serial = if digits ~= nil then tonumber(digits) else nil
    if serial == nil then
        return
    end
    if ev.entity == nil then
        pending[serial] = nil
        return
    end
    sim.timer.schedule({
        id = seat_stock.TIMER,
        scope = ev.entity,
        delay_seconds = SETTLE_SECONDS,
        payload = { serial = serial },
    })
end

function seat_stock.on_timer_fire(ev: TimerFirePayload): ()
    local serial: number = ev.payload.serial
    local stock = pending[serial]
    pending[serial] = nil
    local thing = ev.scope_entity
    if stock == nil or thing == nil or not thing.alive or not stock.holder.alive then
        return
    end
    sim.entity.transfer({
        entity = thing,
        to = { holder = stock.holder, seat = stock.seat },
        reason = "seat_stock",
        token = seat_stock.TOKEN,
    })
end

function seat_stock.reset(): ()
    table.clear(pending)
end

return seat_stock
