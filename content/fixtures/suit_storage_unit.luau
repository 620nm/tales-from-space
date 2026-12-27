local cell_gear = require("@lib/cell_gear")
local media_drive = require("@lib/media_drive")

-- What a suit storage unit does: right-click swings its door, and while that
-- is open a click takes the next thing out or puts one back (tg
-- suit_storage_unit.dm:350-425; tg asks which with a radial menu, this hands
-- them over in `TAKE_ORDER`). Fed, it charges the cells of what it holds.
local content = { id = "suit_storage_unit" }

local TAKE_ORDER = { "helmet", "suit", "mask", "storage" }
local CLOSED = "closed"
-- One electrical pass (the engine's docs/power/pass.md), so what is billed
-- and what is given keep step.
local CHARGE_SECONDS = 2
local CHARGE_TIMER = "lunatic/tfs:suit_storage_charge"

-- Prototype -> its own picture in the open unit; anything else wears tg's.
local suit_pictures: { [string]: string } = { hea_suit = "suit_storage_unit_suit_hea" }
local SUIT_PICTURES = table.freeze(suit_pictures)
local helmet_pictures: { [string]: string } = { hea_helmet = "suit_storage_unit_helmet_hea" }
local HELMET_PICTURES = table.freeze(helmet_pictures)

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

    local function charge_later(unit: Handle): ()
        sim.timer.schedule({ id = CHARGE_TIMER, scope = unit, delay_seconds = CHARGE_SECONDS })
    end

    -- Starts the charger's round while the unit holds anything with a cell.
    local function watch_cells(unit: Handle): ()
        if sim.timer.remaining({ id = CHARGE_TIMER, scope = unit }) ~= nil then
            return
        end
        for _, item in sim.seat.contents(unit) do
            if cell_gear.cell(item) ~= nil then
                charge_later(unit)
                return
            end
        end
    end

    -- One round: the rate is shared between the cells with room
    -- (suit_storage_unit.dm:551-566). A full one is still watched, because
    -- gear put away switched on goes on drawing.
    local timer = sim.define("timer", CHARGE_TIMER, { scope = "entity" })
    timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        local unit = ev.scope_entity
        if unit == nil or not unit.alive then
            return
        end
        local wanting: { cell_gear.CellChargeSample }? = nil
        local celled = false
        for _, item in sim.seat.contents(unit) do
            local present, sample = cell_gear.charge_request(item)
            celled = celled or present
            if sample ~= nil then
                if wanting ~= nil then
                    wanting[#wanting + 1] = sample
                else
                    wanting = { sample }
                end
            end
        end
        local load = sim.light.read(unit)
        if load ~= nil then
            if load.lit and wanting ~= nil then
                local share = (load.watts or 0) * CHARGE_SECONDS / #wanting
                for _, sample in wanting do
                    cell_gear.charge(sample, share)
                end
            end
            if load.enabled ~= (wanting ~= nil) then
                sim.light.set({ entity = unit, enabled = wanting ~= nil })
            end
        end
        if celled then
            charge_later(unit)
        end
    end)

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload)
        local unit = ev.entity
        if unit.state ~= CLOSED then
            sync(unit, true)
        end
        watch_cells(unit)
    end)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        local unit, held = ev.subject, ev.implement
        if ev.gesture == "secondary" then
            return swing(unit, unit.state == CLOSED, ev.at)
        end
        if ev.gesture ~= "primary" then
            return { replaced = false }
        end
        if unit.state == CLOSED then
            return { refused = "lunatic/tfs:fixtures.suit_storage_unit.shut" }
        end
        if held ~= nil then
            return store(unit, held)
        end
        for _, seat in TAKE_ORDER do
            if media_drive.eject(unit, seat, ev.actor, ev.at, nil, "suit_storage_take") then
                return true
            end
        end
        return { refused = "lunatic/tfs:fixtures.suit_storage_unit.empty" }
    end)

    local function restock(holder: Handle?): ()
        if holder == nil or not holder.alive or (holder.base or holder.prototype) ~= content.id then
            return
        end
        watch_cells(holder)
        if holder.state ~= CLOSED then
            sync(holder, true)
        end
    end
    sim.handle("entity.transfer.done", { kind = "react" }, function(ev: EntityTransferDonePayload)
        if ev.result == "done" then
            restock(ev.holder)
            if ev.from_holder ~= ev.holder then
                restock(ev.from_holder)
            end
        end
    end)
end

return content
