-- Receiver gestures and validated actions shared by vault machinery and lathes.
local banks = require("@lib/vault/banks")
local catalog = require("@lib/vault/catalog")
local dispatch = require("@lib/vault/dispatch")
local orders = require("@lib/vault/orders")
local operator = require("@lib/vault/operator")
local panel = require("@lib/vault/panel")
local stock = require("@lib/vault/stock")

local terminal = {}

local WATCH = "lunatic/tfs:vault_equipment"
local FEED = "lunatic/tfs:vault_feed"
local JOB = operator.JOB
local FAILED = "lunatic/tfs:ui.vault.failed"
local DENIED = "lunatic/tfs:lib.vault.department_access"

type Feed = { [string]: number }

-- An offer reserves the source. Only a successful transfer settles that
-- much fresh intake. A deliberate withdrawal stays at the lathe.
local function delivered(machine: Handle, id: string, amount: number): ()
    local feed: Feed? = sim.field.get(machine, FEED)
    if feed and feed[id] then
        feed[id] = math.max(0, feed[id] - amount)
        sim.field.set({ entity = machine, key = FEED, value = feed })
    end
end

local function offer(machine: Handle, feed: Feed): ()
    local reserve = if machine.prototype == "recycler" then 0 else stock.RESERVE
    local counts = stock.read(machine)
    local pending, changed = false, false
    for _, id in stock.MATERIALS do
        if feed[id] then
            local surplus = math.min(feed[id], counts[id] - reserve)
            if surplus <= 0 then
                feed[id] = nil
                changed = true
            else
                changed = changed or surplus ~= feed[id]
                feed[id] = surplus
                pending = true
            end
        end
    end
    if not pending then
        sim.field.clear({ entity = machine, key = FEED })
        return
    end
    if changed then
        sim.field.set({ entity = machine, key = FEED, value = feed })
    end
    local route = orders.find(machine)
    if route then
        for _, id in stock.MATERIALS do
            if feed[id] then
                dispatch.submit(machine, id, feed[id], true, route, reserve)
            end
        end
    end
end

local function exchanged(ev: StoreExchangeDonePayload): ()
    local machine = ev.store
    local token = ev.token
    if not machine or not machine.alive or type(token) ~= "table" or not token.vault then
        return
    end
    if ev.result == "done" then
        local feed: Feed? = sim.field.get(machine, FEED)
        if token.vault == "intake" then
            local id = token.material
            feed = feed or {}
            feed[id] = (feed[id] or 0) + token.amount
            sim.field.set({ entity = machine, key = FEED, value = feed })
        end
        if feed then
            offer(machine, feed)
        end
    end
    panel.refresh(machine)
end

local function refresh(machine: Handle): ()
    if not machine.alive then
        return
    end
    local id = machine.prototype
    if id == "matter_lockbox" then
        local tag = banks.tag(machine)
        local layers: { string } = {}
        if tag ~= "standalone" then
            layers[1] = "matter_lockbox_" .. tag
        end
        sim.appearance.set_layers({ subject = machine, layers = layers })
    elseif id == "matter_conveyor" then
        dispatch.wake(machine)
    elseif id ~= "protolathe" then
        operator.dress(machine)
    end
    panel.refresh(machine)
end

-- Native removal of a neighboring tile need not fire any event on this
-- one. Refresh the bounded tag page, also retrying surplus after an outage.
local function sweep(ev: SweepPagePayload): ()
    for _, machine in ev.entities do
        refresh(machine)
        local feed: Feed? = sim.field.get(machine, FEED)
        if feed and not operator.engaged(machine) then
            offer(machine, feed)
        end
    end
end

function terminal.use(ev: InteractionUsePayload): boolean | { [string]: any }
    local tool = ev.implement
    if tool and (tool.prototype ~= "wrench" or ev.subject.prototype == "matter_conveyor") then
        return operator.intake(ev)
    end
    if not operator.allowed(ev.actor, ev.subject) then
        return { refused = DENIED }
    end
    if tool then
        if ev.subject.state == "panel_open" or operator.engaged(ev.subject) then
            return { refused = "lunatic/tfs:lib.vault.busy" }
        end
        -- A physical release remains usable with a dead cord.
        for _, id in stock.MATERIALS do
            operator.eject(ev.subject, id, true)
        end
        return true
    end
    panel.open(ev.actor, ev.subject)
    return true
end

-- Preserve the initiating actor through the wait. Fabrication revalidates
-- the fitted department, credentials, reach and local balance at both ends.
local function fabricate(actor: Handle, machine: Handle, id: string): boolean
    local recipe = catalog.get(machine, id)
    if not recipe then
        return false
    end
    local route = orders.find(machine)
    local needed = recipe.cost - orders.spendable(machine, recipe.material, route)
    if needed <= 0 then
        return operator.fabricate(actor, machine, id)
    end
    if not route then
        return false
    end
    local ticket = dispatch.submit(machine, recipe.material, needed, false, route, nil, {
        actor = actor, design = id,
    })
    if not ticket then
        return false
    end
    local deadline = sim.tick() + sim.ticks(200)
    if sim.field.set({ entity = machine, key = JOB, value = deadline }) then
        dispatch.cancel(ticket)
        return false
    end
    sim.spawn_task(machine, function()
        -- Sixteen strokes with a full recharge before each take under 200 s.
        for _ = 1, 800 do
            if not machine.alive or sim.field.get(machine, JOB) ~= deadline then
                return
            end
            local valid = sim.tick() < deadline and operator.allowed(actor, machine)
                and sim.entity.in_reach(actor, machine, actor)
                and orders.online(machine) and orders.online(ticket.lift)
            if not valid or not orders.index(ticket) then
                sim.field.clear({ entity = machine, key = JOB })
                if not valid then
                    dispatch.cancel(ticket)
                end
                local ok = valid and orders.spendable(machine, recipe.material, orders.find(machine)) >= recipe.cost
                    and operator.fabricate(actor, machine, id)
                panel.notice(actor, machine, if ok then nil else FAILED)
                return
            end
            sim.sleep(0.25)
        end
    end)
    return true
end

function terminal.act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= panel.CHANNEL then
        return { replaced = false }
    end
    local machine, actor = ev.subject, ev.actor
    if ev.canceled or not operator.allowed(actor, machine) or machine.state == "panel_open"
        or not sim.entity.in_reach(actor, machine, actor) then
        panel.refresh(machine)
        return true
    end
    local role, action, id = machine.prototype, ev.action, ev.value or ""
    local lathe = role == "department_lathe" or role == "protolathe"
    local ok = action == "refresh"
    if not operator.engaged(machine) then
        if action == "fabricate" and role == "department_lathe" then
            ok = fabricate(actor, machine, id)
        elseif stock.valid(id) then
            if action == "eject" or action == "empty" then
                ok = operator.eject(machine, id, action == "empty")
            elseif lathe and action == "send" then
                ok = dispatch.submit(machine, id, stock.count(machine, id), true) ~= nil
            elseif lathe and (action == "request" or action == "batch") then
                ok = dispatch.submit(machine, id, if action == "request" then 1 else 10, false) ~= nil
            end
        end
    end
    panel.notice(actor, machine, if ok then nil else FAILED)
    return true
end

function terminal.install(behavior: Definition, prototype: string): ()
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload)
        sim.tag.add({ entity = ev.entity, tag = WATCH })
        refresh(ev.entity)
    end)
    if prototype == "protolathe" then
        return
    end
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, terminal.use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, terminal.act)
    behavior:handle("structure.changed", { kind = "react" }, function(ev: StructureChangedPayload)
        refresh(ev.structure)
    end)
    if prototype ~= "recycler" then
        behavior:handle("parts.refresh.done", { kind = "react", route = "parts" }, function(ev: PartsRefreshDonePayload)
            refresh(ev.subject)
        end)
    end
    if prototype ~= "matter_lockbox" then
        behavior:handle("flow.source.done", { kind = "react" }, function(ev: FlowSourceDonePayload)
            refresh(ev.subject)
        end)
    end
    if prototype == "matter_conveyor" then
        behavior:handle("rig.play.done", { kind = "react" }, dispatch.played)
    end
end

function terminal.register(): ()
    dispatch.register(delivered)
    operator.register()
    panel.register()
    local fields: { [string]: string } = {}
    for _, id in stock.MATERIALS do
        fields[id] = "int?"
    end
    sim.define("entity_field", FEED, { schema = { kind = "record", fields = fields } })
    sim.define("tag", WATCH, {})
    local watcher = sim.define("sweep", "lunatic/tfs:vault_sweep", {
        tag = WATCH, period_seconds = 1, page_size = 4, max_pages_per_tick = 2,
    })
    watcher:handle("sweep.page", { kind = "react" }, sweep)
    sim.handle("store.exchange.done", { kind = "react" }, exchanged)
    sim.handle("round.bootstrap", { kind = "react" }, panel.reset)
end

return terminal
