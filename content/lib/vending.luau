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
    sim.define("entity_field", STOCK_KEY, {
        schema = { kind = "list", max_len = 64, item = { kind = "int" } },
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

local function read_stock(machine: Handle, shelf: shelves.ShelfConfig): { number }
    local stored = sim.field.get(machine, STOCK_KEY)
    if type(stored) == "table" and #stored == #shelf.vends then
        local copy: { number } = {}
        for i = 1, #shelf.vends do
            copy[i] = stored[i]
        end
        return copy
    end
    local initial: { number } = {}
    for i, row in ipairs(shelf.vends) do
        initial[i] = row.amount
    end
    return initial
end

local function build_view(shelf: shelves.ShelfConfig, stock: { number }): { [string]: any }
    local products = {}
    for i, row in ipairs(shelf.vends) do
        table.insert(products, {
            item = row.item,
            label = row.name,
            sprite = row.sprite,
            category = row.category,
            stock = stock[i],
        })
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

function vending.attach(behavior: Definition): ()
    ensure_fields()
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        if ev.action ~= "vend" then
            return { replaced = false }
        end
        local machine = ev.subject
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
        local stock = read_stock(machine, shelf)
        for i, row in ipairs(shelf.vends) do
            if row.item == wanted then
                local infinite = is_infinite(shelf)
                if not infinite and stock[i] <= 0 then
                    return true
                end
                local refused = sim.entity.spawn({ definition = row.item, at = tile })
                if refused == nil then
                    if not infinite then
                        stock[i] -= 1
                        sim.field.set({ entity = machine, key = STOCK_KEY, value = stock })
                    end
                    if shelf.vend_secs ~= nil and shelf.vend_secs > 0 then
                        sim.field.set({
                            entity = machine,
                            key = READY_KEY,
                            value = now + sim.ticks(shelf.vend_secs),
                        })
                    end
                    sim.sound.play({ sound = "vend", at = tile })
                    ui.update_all({
                        owner = machine,
                        view = build_view(shelf, stock),
                        actions = ACTIONS,
                    })
                end
                return true
            end
        end
        return true
    end)
end

return vending
