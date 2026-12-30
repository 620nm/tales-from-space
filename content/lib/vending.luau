-- Shared pack-driven shelf / vending behavior: opens a script UI document
-- over a machine's catalog in `lib/vending_shelves.luau`, tracks per-entity
-- stock and cooldown in entity fields, and dispenses via `sim.entity.spawn`.
local shelves = require("@lib/vending_shelves")

local STOCK_KEY = "lunatic/tfs:vend_stock"
local READY_KEY = "lunatic/tfs:vend_ready_tick"
local ACTIONS = { vend = 64 }

local vending = {}

-- Active round policy set by the gamemode (`free_build` keeps infinite stock;
-- `space_station` depletes finite shelves).
local infinite_mode = false

function vending.set_infinite_stock(enabled: boolean): ()
    infinite_mode = enabled
end

function vending.stocks(machine: Handle, item_id: string): boolean
    return shelves.stocks(machine.prototype or "", item_id)
end

local fields_defined = false

local function ensure_fields(): ()
    if fields_defined then
        return
    end
    fields_defined = true
    local slots = 0
    for _, shelf in shelves.SHELVES do
        slots = math.max(slots, #shelf.vends)
    end
    sim.define("entity_field", STOCK_KEY, {
        schema = { kind = "list", max_len = slots, item = { kind = "int" } },
        replicate = "server",
    })
    sim.define("entity_field", READY_KEY, {
        schema = { kind = "int" },
        replicate = "server",
    })
end

local function is_infinite(shelf: shelves.ShelfConfig): boolean
    return infinite_mode or shelf.infinite_stock == true
end

local function stored_stock(stored: unknown, shelf: shelves.ShelfConfig): { number }?
    if type(stored) == "table" and #stored == #shelf.vends then
        return stored :: { number }
    end
    return nil
end

local function read_stock(machine: Handle, shelf: shelves.ShelfConfig): { number }
    local stored = stored_stock(sim.field.get(machine, STOCK_KEY), shelf)
    if stored ~= nil then
        local copy: { number } = {}
        for i = 1, #shelf.vends do
            copy[i] = stored[i]
        end
        return copy
    end
    local initial: { number } = {}
    for i, row in shelf.vends do
        initial[i] = row.amount
    end
    return initial
end

local function read_stock_slot(machine: Handle, shelf: shelves.ShelfConfig, slot: number): number
    local stored = stored_stock(sim.field.get(machine, STOCK_KEY), shelf)
    if stored ~= nil then
        return stored[slot]
    end
    return shelf.vends[slot].amount
end

local function build_view(shelf: shelves.ShelfConfig, stock: { number }): { [string]: any }
    local products = {}
    for i, row in shelf.vends do
        products[#products + 1] = {
            item = row.item,
            label = row.name,
            sprite = row.sprite,
            category = row.category,
            stock = stock[i],
        }
    end
    local view: { [string]: any } = {
        kind = "shelf",
        products = products,
    }
    if shelf.ad ~= nil then
        view.notice = shelf.ad
    end
    return view
end

function vending.open(viewer: Handle, machine: Handle): ()
    local shelf = shelves.get(machine.prototype or "")
    if shelf == nil then
        return
    end
    ui.open({
        viewer = viewer,
        owner = machine,
        view = build_view(shelf, read_stock(machine, shelf)),
        actions = ACTIONS,
    })
end

type PendingVend = {
    machine: Handle,
    slot: number,
    shelf: shelves.ShelfConfig,
    infinite: boolean,
}

function vending.attach(behavior: Definition): ()
    ensure_fields()
    local next_vend_token = 0
    local pending_vends: { [number]: PendingVend } = {}
    local in_flight: { [string]: boolean } = {}

    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        if ev.action ~= "vend" then
            return { replaced = false }
        end
        local machine = ev.subject
        local machine_key = tostring(machine)
        if in_flight[machine_key] then
            return true
        end
        if not sim.is_powered(machine) then
            return true
        end
        local shelf = shelves.get(machine.prototype or "")
        if shelf == nil then
            return true
        end
        local now = sim.tick()
        if shelf.vend_secs ~= nil and shelf.vend_secs > 0 then
            local ready = sim.field.get(machine, READY_KEY)
            if type(ready) == "number" and now < ready then
                return true
            end
        end
        local tile = machine.tile
        if tile == nil then
            return true
        end
        local wanted = ev.value
        if type(wanted) ~= "string" then
            return true
        end
        for i, row in shelf.vends do
            if row.item == wanted then
                local infinite = is_infinite(shelf)
                if not infinite and read_stock_slot(machine, shelf, i) <= 0 then
                    return true
                end
                next_vend_token += 1
                local token = next_vend_token
                pending_vends[token] = {
                    machine = machine,
                    slot = i,
                    shelf = shelf,
                    infinite = infinite,
                }
                in_flight[machine_key] = true
                local refused = sim.entity.spawn({ definition = row.item, at = tile, token = token })
                if refused ~= nil then
                    pending_vends[token] = nil
                    in_flight[machine_key] = nil
                end
                return true
            end
        end
        return true
    end)

    -- Commit stock deduction, cooldown, sound, and shelf UI refresh only once
    -- `sim.entity.spawn` actually succeeds at apply time (e.g. standable turf).
    behavior:handle(
        "entity.spawn.done",
        { kind = "react", issued_by_me = true },
        function(ev: EntitySpawnDonePayload)
            local token = ev.token
            if type(token) ~= "number" then
                return
            end
            local pending = pending_vends[token]
            pending_vends[token] = nil
            if pending == nil then
                return
            end
            local machine = pending.machine
            in_flight[tostring(machine)] = nil
            if ev.result ~= "done" or not machine.alive then
                return
            end
            local shelf = pending.shelf
            local stock = read_stock(machine, shelf)
            if not pending.infinite and stock[pending.slot] > 0 then
                stock[pending.slot] -= 1
                sim.field.set({ entity = machine, key = STOCK_KEY, value = stock })
            end
            if shelf.vend_secs ~= nil and shelf.vend_secs > 0 then
                sim.field.set({
                    entity = machine,
                    key = READY_KEY,
                    value = sim.tick() + sim.ticks(shelf.vend_secs),
                })
            end
            local at = machine.tile
            if at ~= nil then
                sim.sound.play({ sound = "vend", at = at })
            end
            ui.update_all({
                owner = machine,
                view = build_view(shelf, stock),
                actions = ACTIONS,
            })
        end
    )
end

return vending
