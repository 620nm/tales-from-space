local media_drive = require("@lib/media_drive")
local ui_label = require("@lib/ui_label")

-- Worn gear that runs off one power cell in its own socket: the cell's
-- gestures, what the gear has drawn, and the wearer's readout of it
-- (ui/documents/gear-power.ts). The gear's roster file says when it draws and how much
-- (items/gear/hea_helmet.luau, items/gear/hea_suit.luau).
local cell_gear = {}

cell_gear.SEAT = "cell"
cell_gear.TAG = "power_cell"
-- How often running gear is billed and its readout refreshed.
cell_gear.TICK_SECONDS = 1

-- Joules drawn and not yet taken from the cell: every write of a cell is a
-- ledger row, so the draw is settled in lumps.
local OWED_FIELD = "lunatic/tfs:cell_owed_j"
local SETTLE_J = 600

local NO_CELL = "lunatic/tfs:lib.cell_gear.no_cell"
local EXAMINE_CELL = "lunatic/tfs:lib.cell_gear.examine_cell"
local EXAMINE_EMPTY = "lunatic/tfs:lib.cell_gear.examine_empty"

local CHANNEL = "gear"
local no_actions: { [string]: number } = {}
local NO_ACTIONS = table.freeze(no_actions)

export type GearStatus = "on" | "off"
-- `watts` is the draw the time left is counted at; nil while nothing draws.
export type GearReadout = { status: GearStatus, watts: number?, core_k: number? }
export type Gear = {
    prototype: string,
    slot: string,
    label: string,
    order: number,
    readout: (item: Handle) -> GearReadout,
    -- The cell is about to leave: stop, and answer the joules drawn since the
    -- last `draw`.
    unpowered: (item: Handle) -> number,
    -- The cell has changed.
    refitted: (item: Handle) -> (),
}

function cell_gear.cell(item: Handle): Handle?
    return sim.seat.contents(item, cell_gear.SEAT)[1]
end

-- The joules `item` can still draw.
function cell_gear.left(item: Handle): number
    local cell = cell_gear.cell(item)
    local store = if cell ~= nil then sim.flow.store(cell) else nil
    if store == nil then
        return 0
    end
    local owed: number = sim.field.get(item, OWED_FIELD) or 0
    return math.max(0, store.charge_j - owed)
end

-- Takes what `item` has drawn, and `last` more, out of `cell`. A write is not
-- readable until its handler ends, so nothing here reads one back.
local function settle(item: Handle, cell: Handle, last: number): ()
    local owed: number = (sim.field.get(item, OWED_FIELD) or 0) + last
    local store = sim.flow.store(cell)
    if owed <= 0 or store == nil then
        return
    end
    sim.property.set({
        subject = cell,
        values = { ["cell.charge_j"] = math.max(0, store.charge_j - owed) },
    })
    sim.field.set({ entity = item, key = OWED_FIELD, value = 0 })
end

-- Draws up to `joules`; answers how much the cell had to give.
function cell_gear.draw(item: Handle, joules: number): number
    local cell = cell_gear.cell(item)
    local left = cell_gear.left(item)
    if cell == nil or left <= 0 or joules <= 0 then
        return 0
    end
    local drawn = math.min(joules, left)
    local owed: number = (sim.field.get(item, OWED_FIELD) or 0) + drawn
    if owed < SETTLE_J and drawn < left then
        sim.field.set({ entity = item, key = OWED_FIELD, value = owed })
        return drawn
    end
    local store = sim.flow.store(cell)
    if store ~= nil then
        sim.property.set({
            subject = cell,
            values = { ["cell.charge_j"] = math.max(0, store.charge_j - owed) },
        })
    end
    sim.field.set({ entity = item, key = OWED_FIELD, value = 0 })
    return drawn
end

-- The tile `item` is on, through whoever or whatever holds it.
function cell_gear.site_of(item: Handle): TileAddress?
    local at: Handle? = item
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

-- The body wearing `item` in `slot`.
function cell_gear.wearer(item: Handle, slot: string): Handle?
    local holder = sim.custody.holder(item)
    if holder == nil or sim.body.read(holder) == nil then
        return nil
    end
    return if sim.seat.contents(holder, slot)[1] == item then holder else nil
end

-- What the wearer's screen draws; gear that is only carried draws nothing.
-- `now` stands in for a reading this handler has just changed.
local function view_of(gear: Gear, item: Handle, now: GearReadout?): JsonObjectInput
    if cell_gear.wearer(item, gear.slot) == nil then
        return { presentation = "gear" }
    end
    local cell = cell_gear.cell(item)
    local store = if cell ~= nil then sim.flow.store(cell) else nil
    local read = now or gear.readout(item)
    local left = cell_gear.left(item)
    local watts = read.watts
    return {
        presentation = "gear",
        gear = {
            label = ui_label.pack(gear.label),
            order = gear.order,
            status = if store == nil then "empty" elseif left <= 0 then "flat" else read.status,
            charge = if store ~= nil and store.capacity_j > 0 then left / store.capacity_j else 0,
            watts = watts,
            seconds_left = if watts ~= nil and watts > 0 then left // watts else nil,
            core_c = if read.core_k ~= nil then read.core_k - 273.15 else nil,
        },
    }
end

-- Refreshes the readout of whoever holds `item`.
function cell_gear.show(gear: Gear, item: Handle, now: GearReadout?): ()
    local holder = sim.custody.holder(item)
    if holder == nil or sim.body.read(holder) == nil then
        return
    end
    ui.update({
        viewer = holder,
        owner = item,
        channel = CHANNEL,
        view = view_of(gear, item, now),
        actions = NO_ACTIONS,
    })
end

local function remove_cell(gear: Gear, ev: InteractionUsePayload): boolean | { refused: string }
    local item = ev.subject
    local cell = cell_gear.cell(item)
    if cell == nil then
        return { refused = NO_CELL }
    end
    settle(item, cell, gear.unpowered(item))
    media_drive.eject(item, cell_gear.SEAT, ev.actor, ev.at, nil, "gear_cell_remove")
    return true
end

-- A cell in the socket already changes places with the one in the hand.
local function insert_cell(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local item, actor, held = ev.subject, ev.actor, ev.implement
    if held == nil or not item:item_slot_accepts(cell_gear.SEAT, held) then
        return { replaced = false }
    end
    local spent = cell_gear.cell(item)
    if spent ~= nil then
        settle(item, spent, 0)
    end
    local hand = media_drive.hand_holding(actor, held)
    local landing = item.tile or actor.tile or ev.at
    sim.entity.transfer({
        entity = held,
        to = { holder = item, seat = cell_gear.SEAT },
        displace_to = if hand ~= nil then { holder = actor, seat = hand } else landing,
        fallback_to = landing,
        reason = "gear_cell_insert",
    })
    return true
end

local function examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local item = ev.subject
    local cell = if item ~= nil then cell_gear.cell(item) else nil
    local store = if cell ~= nil then sim.flow.store(cell) else nil
    if item == nil or cell == nil or store == nil or store.capacity_j <= 0 then
        lines[#lines + 1] = { key = "gear_cell", message = sim.msg(EXAMINE_EMPTY, {}) }
        return { lines = lines }
    end
    local percent = (100 * cell_gear.left(item) / store.capacity_j + 0.5) // 1
    lines[#lines + 1] = {
        key = "gear_cell",
        message = sim.msg(EXAMINE_CELL, {
            cell = cell.name or cell.prototype or "?",
            percent = sim.qty(percent, "percent", { precision = "integer" }),
        }),
    }
    return { lines = lines }
end

-- Binds the socket and the readout to `gear`'s behavior. `use` answers every
-- self-use gesture but Alt+click, which takes the cell out.
function cell_gear.attach(
    behavior: Definition,
    gear: Gear,
    use: (InteractionUsePayload) -> boolean | { replaced: boolean } | { refused: string }
): ()
    behavior:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        if ev.gesture == "alt_primary" then
            return remove_cell(gear, ev)
        end
        return use(ev)
    end)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, insert_cell)
    behavior:handle("examine.lines", { kind = "transform" }, examine_lines)
    behavior:handle("inventory.present", { kind = "react" }, function(ev: InventoryPresentPayload)
        if ev.initial then
            ui.open({
                viewer = ev.actor,
                owner = ev.subject,
                channel = CHANNEL,
                view = view_of(gear, ev.subject, nil),
                actions = NO_ACTIONS,
                possession = true,
                usable_while_uncontrollable = true,
                presentation_key = "gear/" .. gear.prototype,
            })
        else
            cell_gear.show(gear, ev.subject, nil)
        end
    end)
    sim.handle("entity.transfer.done", { kind = "react" }, function(ev: EntityTransferDonePayload)
        if ev.result ~= "done" then
            return
        end
        local item = if ev.seat == cell_gear.SEAT then ev.holder else nil
        if item == nil and ev.from_seat == cell_gear.SEAT then
            item = ev.from_holder
        end
        if item == nil or not item.alive or item.prototype ~= gear.prototype then
            return
        end
        -- A cell anything else took out still owes what the gear drew.
        if ev.from_holder == item and ev.holder ~= item then
            settle(item, ev.entity, 0)
        end
        sim.hints.set_flag({ entity = item, flag = "cell", on = cell_gear.cell(item) ~= nil })
        local at = cell_gear.site_of(item)
        if at ~= nil then
            sim.sound.play({ sound = "click", at = at })
        end
        gear.refitted(item)
        cell_gear.show(gear, item, nil)
    end)
    -- Its first cell came with it.
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload)
        sim.hints.set_flag({ entity = ev.entity, flag = "cell", on = cell_gear.cell(ev.entity) ~= nil })
    end)
end

-- The declarations every gear shares; once, from content/main.luau.
function cell_gear.register(): ()
    sim.define("entity_field", OWED_FIELD, { schema = "float", replicate = "server" })
    sim.define("message", EXAMINE_EMPTY, { placeholders = {} })
    sim.define("message", EXAMINE_CELL, { placeholders = { "cell", "percent" } })
end

return cell_gear
