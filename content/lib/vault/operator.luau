-- Local sheet exchanges and the department lathe's powered work cycle.
local printing = require("@lib/printing")
local catalog = require("@lib/vault/catalog")
local stock = require("@lib/vault/stock")

local operator = {}

operator.JOB = "lunatic/tfs:vault_waiting_design"
local BUSY = "lunatic/tfs:department_lathe_busy"
local RECYCLING = "lunatic/tfs:recycler_running"
local CYCLE_S = 1
local IDLE_W, ACTIVE_W = 50, 1000
local SCRAP: { [string]: string } = {
    shard = "glass",
    machine_remains = "metal",
}
local REFUSAL: { [string]: string } = {
    access = "lunatic/tfs:lib.vault.department_access",
    busy = "lunatic/tfs:lib.vault.busy",
    full = "lunatic/tfs:lib.vault.full",
    intake = "lunatic/tfs:lib.vault.intake_failed",
    interrupted = "lunatic/tfs:lib.vault.print_interrupted",
    offline = "lunatic/tfs:lib.vault.intake_offline",
    open = "lunatic/tfs:lib.vault.panel_open",
}
table.freeze(SCRAP)
table.freeze(REFUSAL)

local function endpoint(id: string?): boolean
    return id == "department_lathe" or id == "protolathe" or id == "recycler"
end

local function draw(machine: Handle, active: boolean): ()
    local id = machine.base or machine.prototype
    local layers: { string } = {}
    if id == "department_lathe" then
        local department = catalog.department(machine)
        if department then
            layers[1] = "department_lathe_" .. department
            if active then
                layers[2] = "department_lathe_active"
            end
        end
    elseif id == "recycler" then
        if active then
            layers[1] = "recycler_active"
        end
    else
        return
    end
    sim.appearance.set_layers({ subject = machine, layers = layers })
end

local function working(machine: Handle, active: boolean): boolean
    local watts = if active then ACTIVE_W else IDLE_W
    local refusal = sim.property.set({ subject = machine, values = { draw_w = watts } })
    draw(machine, active and refusal == nil)
    return refusal == nil
end

local function recycling(machine: Handle): boolean
    return sim.timer.remaining({ scope = machine, id = RECYCLING, key = "cycle" }) ~= nil
end

local function cooled(ev: TimerFirePayload): ()
    local machine = ev.scope_entity
    if machine and machine.alive and not recycling(machine) then
        working(machine, false)
    end
end

function operator.register(): ()
    sim.define("entity_field", operator.JOB, { schema = "int" })
    sim.define("entity_field", BUSY, { schema = "float", replicate = "server" })
    local timer = sim.define("timer", RECYCLING, { scope = "entity", keyed = true })
    timer:handle("timer.fire", { kind = "react" }, cooled)
    for _, key in REFUSAL do
        sim.define("message", key, { placeholders = {} })
    end
end

function operator.allowed(actor: Handle, machine: Handle): boolean
    if not actor.alive or not machine.alive then
        return false
    end
    if (machine.base or machine.prototype) ~= "department_lathe" then
        return true
    end
    local department = catalog.department(machine)
    if not department then
        return false
    end
    -- Station doors may accept a stale derivation. A department order never does.
    local verdict = sim.access.check({ actor = actor, requires = "station." .. department })
    return verdict.allowed and verdict.reason == "granted"
end

function operator.busy(machine: Handle): boolean
    return machine.alive and printing.busy(machine, BUSY)
end

function operator.engaged(machine: Handle): boolean
    return operator.busy(machine) or (sim.field.get(machine, operator.JOB) or 0) > sim.tick()
end

function operator.dress(machine: Handle): ()
    if not machine.alive then
        return
    end
    local running = machine.state ~= "panel_open" and sim.is_powered(machine)
    if printing.recover(machine, BUSY) then
        working(machine, false)
        return
    end
    if not running and operator.busy(machine) then
        sim.field.clear({ entity = machine, key = BUSY })
        working(machine, false)
        return
    end
    draw(machine, running and (operator.busy(machine) or recycling(machine)))
end

function operator.intake(ev: InteractionUsePayload): boolean | { [string]: any }
    local machine, item = ev.subject, ev.implement
    if ev.gesture ~= "primary" or item == nil or not item.alive or not machine.alive then
        return { replaced = false }
    end
    local id, input = machine.base or machine.prototype, item.prototype
    if not endpoint(id) or not input then
        return { replaced = false }
    end
    local scrap = if id == "recycler" then SCRAP[input] else nil
    local material = scrap or input
    if not stock.valid(material) then
        return { replaced = false }
    end
    if not operator.allowed(ev.actor, machine) then
        return { refused = REFUSAL.access }
    end
    if machine.state == "panel_open" then
        return { refused = REFUSAL.open }
    end
    if not sim.is_powered(machine) then
        return { refused = REFUSAL.offline }
    end
    if operator.busy(machine) then
        return { refused = REFUSAL.busy }
    end

    local space = stock.ENDPOINT_CAP - stock.count(machine, material)
    local amount = math.min(space, if scrap then 1 else item.count or 1)
    if amount < 1 then
        return { refused = REFUSAL.full }
    end
    local refusal = sim.store.exchange({
        consume = {
            item = item,
            units = if scrap then nil else amount,
            require_held = true,
            contents = "refuse",
        },
        credit = { store = machine, resource = material, amount = amount },
        reason = "vault_intake",
        token = { vault = "intake", material = material, amount = amount },
    })
    if refusal then
        return { refused = REFUSAL.intake }
    end
    if id == "recycler" then
        local timer: TimerScheduleCommand = { scope = machine, id = RECYCLING, key = "cycle", delay_seconds = CYCLE_S }
        if sim.timer.schedule(timer) == nil then
            working(machine, true)
        end
    end
    return true
end

-- The panel checks actor access before letting the operator eject without power.
function operator.eject(machine: Handle, material: string, all: boolean): boolean
    if not machine.alive or operator.busy(machine) or not stock.valid(material) then
        return false
    end
    local id, at = machine.base or machine.prototype, machine.tile
    if not at or (id ~= "matter_lockbox" and not endpoint(id)) then
        return false
    end
    local amount = if all then stock.count(machine, material) else math.min(stock.count(machine, material), 1)
    if amount < 1 then
        return false
    end
    return sim.store.exchange({
        spend = { store = machine, resource = material, amount = amount },
        mint = { prototype = material, units = amount, at = at },
        reason = "vault_eject",
        token = { vault = "eject", material = material },
    }) == nil
end

local function ready(actor: Handle, machine: Handle, id: string): catalog.Recipe?
    if
        not operator.allowed(actor, machine)
        or machine.state == "panel_open"
        or not sim.is_powered(machine)
        or not sim.entity.in_reach(actor, machine, actor)
    then
        return nil
    end
    local recipe = catalog.get(machine, id)
    if recipe and stock.count(machine, recipe.material) >= recipe.cost then
        return recipe
    end
    return nil
end

function operator.fabricate(actor: Handle, machine: Handle, id: string): boolean
    if operator.busy(machine) or not ready(actor, machine, id) then
        return false
    end
    local deadline = sim.seconds(sim.tick() + sim.ticks(CYCLE_S))
    if sim.field.set({ entity = machine, key = BUSY, value = deadline }) then
        return false
    end
    if not working(machine, true) then
        sim.field.clear({ entity = machine, key = BUSY })
        return false
    end
    sim.spawn_task(machine, function()
        sim.sleep(CYCLE_S)
        if not machine.alive or sim.field.get(machine, BUSY) ~= deadline then
            return
        end
        sim.field.clear({ entity = machine, key = BUSY })
        working(machine, false)
        local recipe, at = ready(actor, machine, id), machine.tile
        if recipe and at then
            local refusal = sim.store.exchange({
                spend = { store = machine, resource = recipe.material, amount = recipe.cost },
                mint = { prototype = recipe.id, at = at },
                reason = "vault_print",
                token = { vault = "print", material = recipe.material },
            })
            if not refusal then
                return
            end
        end
        if actor.alive then
            sim.message.send({ recipient = actor, message = sim.msg(REFUSAL.interrupted, {}) })
        end
    end)
    return true
end

return operator
