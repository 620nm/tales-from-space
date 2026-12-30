-- One stock reading per machine refresh. Notices and access belong to each reader.
local ui_label = require("@lib/ui_label")
local banks = require("@lib/vault/banks")
local catalog = require("@lib/vault/catalog")
local orders = require("@lib/vault/orders")
local motion = require("@lib/vault/motion")
local operator = require("@lib/vault/operator")
local stock = require("@lib/vault/stock")

local panel = {}

type Role = "matter_lockbox" | "matter_conveyor" | "department_lathe" | "protolathe" | "recycler"
type Material = {
    id: string, sprite: string, label: ui_label.PackLabel, local_count: number, vault_count: number,
}
type Design = {
    id: string, sprite: string, label: ui_label.PackLabel,
    material: ui_label.PackLabel, material_id: string, cost: number,
}
type View = {
    kind: string,
    role: Role,
    title: ui_label.PackLabel,
    status: ui_label.PackLabel,
    notice: ui_label.PackLabel?,
    powered: boolean,
    connected: boolean,
    queued: number,
    capacity: number,
    used: number,
    left: number,
    right: number,
    charge_j: number,
    capacity_j: number,
    materials: { Material },
    designs: { Design },
}
type Reader = { actor: Handle, notice: ui_label.PackLabel?, revision: number }

panel.CHANNEL = "matter_vault"
local MAX_READERS = 8
local READERS_FULL = "lunatic/tfs:lib.vault.readers_full"
local ACTIONS: { [Role]: { [string]: number } } = {
    matter_conveyor = { refresh = 4 },
    matter_lockbox = { refresh = 4, eject = 64, empty = 64 },
    recycler = { refresh = 4, eject = 64, empty = 64 },
    protolathe = { refresh = 4, eject = 64, empty = 64, request = 64, batch = 64, send = 64 },
    department_lathe = {
        refresh = 4, eject = 64, empty = 64, request = 64, batch = 64, send = 64, fabricate = 64,
    },
}
for _, actions in ACTIONS do
    table.freeze(actions)
end
table.freeze(ACTIONS)

-- Bounded, insertion-ordered document cache. Failed publications retire closed windows.
local readers: { [string]: { Reader } } = {}
local revision = 0

local function role_of(machine: Handle): Role?
    if not machine.alive or machine.state == "panel_open" then
        return nil
    end
    local role = machine.base or machine.prototype
    if role == "matter_conveyor" or role == "matter_lockbox" or role == "department_lathe"
        or role == "protolathe" or role == "recycler"
    then
        return role
    end
    return nil
end

local function entity_label(id: string): ui_label.PackLabel
    return ui_label.pack("lunatic/tfs:entity." .. id .. ".name")
end

local function status(role: Role, powered: boolean, connected: boolean, capacity: number, full: boolean): ui_label.PackLabel
    if role == "matter_lockbox" then
        return ui_label.pack("lunatic/tfs:ui.vault.status.local")
    elseif not powered then
        return ui_label.pack("lunatic/tfs:ui.vault.status.unpowered")
    elseif role == "matter_conveyor" then
        return ui_label.pack(if not connected then "lunatic/tfs:ui.vault.status.offline"
            elseif capacity == 0 then "lunatic/tfs:ui.vault.status.no_boxes"
            elseif full then "lunatic/tfs:ui.vault.status.full"
            else "lunatic/tfs:ui.vault.status.online")
    end
    return ui_label.pack(if connected then "lunatic/tfs:ui.vault.status.connected"
        else "lunatic/tfs:ui.vault.status.disconnected")
end

local function snapshot(machine: Handle, role: Role): View
    local conveyor = role == "matter_conveyor"
    local box = role == "matter_lockbox"
    local powered = box or sim.is_powered(machine)
    local lift: Handle? = nil
    local array: banks.Array? = nil
    local capacity = 0
    if conveyor then
        lift = machine
        array = banks.scan(machine)
        capacity = array.left.capacity + array.right.capacity
    elseif box then
        capacity = stock.capacity(machine)
    else
        local route = orders.find(machine)
        if route then
            lift, array = route.lift, route.array
        end
        capacity = #stock.MATERIALS * stock.ENDPOINT_CAP
    end
    local connected = if conveyor then orders.online(machine) else lift ~= nil
    local left = if array then array.left.used else 0
    local right = if array then array.right.used else 0
    local counts = if conveyor then nil else stock.read(machine)
    local materials: { Material } = {}
    local used = 0
    for i, id in stock.MATERIALS do
        local count = if counts then counts[id] else 0
        used += count
        materials[i] = {
            id = id,
            sprite = if id == "plastic_sheet" then "plasteel" else id,
            label = entity_label(id),
            local_count = count,
            vault_count = if array then banks.available(array, id) else 0,
        }
    end
    local designs: { Design } = {}
    local department = if role == "department_lathe" then catalog.department(machine) else nil
    if department then
        for i, recipe in catalog.list(machine) do
            designs[i] = {
                id = recipe.id,
                sprite = recipe.sprite,
                label = entity_label(recipe.id),
                material = entity_label(recipe.material),
                material_id = recipe.material,
                cost = recipe.cost,
            }
        end
    end
    return {
        kind = panel.CHANNEL,
        role = role,
        title = if department then ui_label.pack("lunatic/tfs:ui.vault.lathe." .. department)
            else entity_label(role),
        status = status(role, powered, connected, capacity, array ~= nil and array.left.room + array.right.room == 0),
        notice = if role == "department_lathe" and operator.engaged(machine)
            then ui_label.pack("lunatic/tfs:ui.vault.waiting") else nil,
        powered = powered,
        connected = connected,
        queued = if lift then #orders.list(lift) else 0,
        capacity = capacity,
        used = if conveyor then left + right else used,
        left = left,
        right = right,
        charge_j = if conveyor then motion.charge(machine) else 0,
        capacity_j = if conveyor then motion.CAPACITY_J else 0,
        materials = materials,
        designs = designs,
    }
end

local function permitted(actor: Handle, machine: Handle): boolean
    return operator.allowed(actor, machine) and sim.entity.in_reach(actor, machine, actor)
end

local function publish(machine: Handle, owner: string, reader: Reader, view: View, opening: boolean): boolean
    revision += 1
    reader.revision = revision
    local token = { kind = panel.CHANNEL, owner = owner, revision = revision }
    if opening then
        return ui.open({
            viewer = reader.actor,
            owner = machine,
            channel = panel.CHANNEL,
            presentation_key = "matter/vault",
            actions = ACTIONS[view.role],
            view = view,
            token = token,
        }) == nil
    end
    if reader.notice then
        view = table.clone(view)
        view.notice = reader.notice
    end
    return ui.update({
        viewer = reader.actor,
        owner = machine,
        channel = panel.CHANNEL,
        actions = ACTIONS[view.role],
        view = view,
        token = token,
    }) == nil
end

local function drop(owner: string, group: { Reader }, i: number): ()
    table.remove(group, i)
    if #group == 0 then
        readers[owner] = nil
    end
end

-- An update can be admitted before the host sees a close. Only retire the
-- exact publication that failed, never a window the same actor has reopened.
local function completed(ev: UiOpenDonePayload | UiUpdateDonePayload): ()
    if ev.result == "done" or ev.reason == "viewer_disabled" or type(ev.token) ~= "table" then
        return
    end
    local token = ev.token :: { [string]: unknown }
    local owner = token.owner
    if token.kind ~= panel.CHANNEL or type(owner) ~= "string" then
        return
    end
    local group = readers[owner]
    if group then
        for i, reader in group do
            if reader.revision == token.revision then
                drop(owner, group, i)
                return
            end
        end
    end
end

local function update(machine: Handle, recipient: Handle?, key: string?): ()
    local owner = tostring(machine)
    local group = readers[owner]
    if not group then
        return
    end
    local role = role_of(machine)
    local shared: View? = nil
    for i = #group, 1, -1 do
        local reader = group[i]
        local actor = reader.actor
        if recipient and actor ~= recipient then
            continue
        end
        if not role or not permitted(actor, machine) then
            if actor.alive and machine.alive then
                ui.close_all({ owner = machine, viewer = actor, channel = panel.CHANNEL })
            end
            drop(owner, group, i)
            continue
        end
        if recipient then
            reader.notice = if key then ui_label.pack(key) else nil
        end
        shared = shared or snapshot(machine, role)
        if not publish(machine, owner, reader, shared, false) then
            drop(owner, group, i)
        end
    end
end

function panel.open(actor: Handle, machine: Handle): ()
    local role = role_of(machine)
    if not role or not permitted(actor, machine) then
        update(machine, actor, nil)
        return
    end
    local owner = tostring(machine)
    local group: { Reader } = readers[owner] or {}
    for i, reader in group do
        if reader.actor == actor then
            drop(owner, group, i)
            break
        end
    end
    if #group >= MAX_READERS then
        sim.message.send({ recipient = actor, message = sim.msg(READERS_FULL, {}) })
        return
    end
    local reader: Reader = { actor = actor, notice = nil, revision = 0 }
    if publish(machine, owner, reader, snapshot(machine, role), true) then
        group[#group + 1] = reader
        readers[owner] = group
    end
end

function panel.refresh(machine: Handle): ()
    update(machine, nil, nil)
end

function panel.notice(actor: Handle, machine: Handle, key: string?): ()
    update(machine, actor, key)
end

function panel.reset(): ()
    table.clear(readers)
end

function panel.register(): ()
    sim.define("message", READERS_FULL, { placeholders = {} })
    sim.handle("ui.open.done", { kind = "react" }, completed)
    sim.handle("ui.update.done", { kind = "react" }, completed)
end

return panel
