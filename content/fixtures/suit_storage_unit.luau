local media_drive = require("@lib/media_drive")
local seat_stock = require("@lib/seat_stock")

-- What a suit storage unit does when it is clicked: open, take the next thing
-- out, put one back, close (tg suit_storage_unit.dm:350-425; tg asks which
-- with a radial menu, this hands them over in `TAKE_ORDER`).
local content = { id = "suit_storage_unit" }

local TAKE_ORDER = { "helmet", "suit", "mask", "storage" }
local CLOSED = "closed"

-- Prototype -> its own picture in the open unit; anything else wears tg's.
local suit_pictures: { [string]: string } = { hea_suit = "suit_storage_unit_suit_hea" }
local SUIT_PICTURES = table.freeze(suit_pictures)
local helmet_pictures: { [string]: string } = { hea_helmet = "suit_storage_unit_helmet_hea" }
local HELMET_PICTURES = table.freeze(helmet_pictures)

-- What each variant arrives holding, by seat.
local stock: { [string]: { [string]: string } } = {
    ["suit_storage_unit.hea"] = { suit = "hea_suit", helmet = "hea_helmet" },
}
local STOCK = table.freeze(stock)

if sim ~= nil then
    local function held_in(unit: Handle, seat: string): Handle?
        return sim.seat.contents(unit, seat)[1]
    end

    -- Paints an open unit after what it holds; a shut one shows nothing.
    local function sync(unit: Handle, open: boolean): ()
        local layers: { string } = {}
        local state = CLOSED
        if open then
            local suit = held_in(unit, "suit")
            local helmet = held_in(unit, "helmet")
            local storage = held_in(unit, "storage")
            if suit ~= nil then
                layers[#layers + 1] = SUIT_PICTURES[suit.prototype or ""] or "suit_storage_unit_suit"
            end
            if helmet ~= nil then
                layers[#layers + 1] = HELMET_PICTURES[helmet.prototype or ""]
                    or "suit_storage_unit_helmet"
            end
            if storage ~= nil then
                layers[#layers + 1] = "suit_storage_unit_storage"
            end
            -- tg draws no mask (suit_storage_unit.dm:229-238).
            local stocked = #layers > 0 or held_in(unit, "mask") ~= nil
            state = if stocked then "open" else "open_empty"
        end
        if unit.state ~= state then
            sim.appearance.set_state({ entity = unit, state = state })
        end
        sim.appearance.set_layers({ subject = unit, layers = layers })
    end

    local function swing(unit: Handle, open: boolean, at: TileAddress): boolean
        sync(unit, open)
        sim.sound.play({ sound = if open then "locker_open" else "locker_close", at = at })
        return true
    end

    local function store(unit: Handle, held: Handle): boolean | { replaced: boolean } | { refused: string }
        for _, seat in TAKE_ORDER do
            if unit:item_slot_accepts(seat, held) then
                if held_in(unit, seat) ~= nil then
                    return { refused = "lunatic/tfs:fixtures.suit_storage_unit.occupied" }
                end
                sim.entity.transfer({
                    entity = held,
                    to = { holder = unit, seat = seat },
                    reason = "suit_storage_store",
                })
                return true
            end
        end
        return { replaced = false }
    end

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload)
        local unit = ev.entity
        for _, seat in TAKE_ORDER do
            local definition = (STOCK[unit.prototype or ""] or {})[seat]
            if definition ~= nil then
                seat_stock.fill(unit, seat, definition)
            end
        end
        if unit.state ~= CLOSED then
            sync(unit, true)
        end
    end)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        local unit, held = ev.subject, ev.implement
        if unit.state == CLOSED then
            if ev.gesture ~= "primary" then
                return { replaced = false }
            end
            return swing(unit, true, ev.at)
        end
        if ev.gesture == "alt_primary" then
            return swing(unit, false, ev.at)
        end
        if held ~= nil then
            return store(unit, held)
        end
        for _, seat in TAKE_ORDER do
            if media_drive.eject(unit, seat, ev.actor, ev.at, nil, "suit_storage_take") then
                return true
            end
        end
        return swing(unit, false, ev.at)
    end)

    local function repaint(holder: Handle?): ()
        if holder ~= nil
            and holder.alive
            and (holder.base or holder.prototype) == content.id
            and holder.state ~= CLOSED
        then
            sync(holder, true)
        end
    end
    sim.handle("entity.transfer.done", { kind = "react" }, function(ev: EntityTransferDonePayload)
        if ev.result == "done" then
            repaint(ev.holder)
            if ev.from_holder ~= ev.holder then
                repaint(ev.from_holder)
            end
        end
    end)
end

return content
