-- Pack-owned control panels for pipe-network machines (vent, flow, filter,
-- mixer, thermomachine) and remote endpoint controls on an air alarm.
-- Each local window streams its declared native properties (`live`) and
-- writes through `sim.property.set`; an air alarm streams linked endpoints
-- (`live.linked`) and resolves every remote target strictly through
-- `sim.link.recipients(ev.subject)`.
local pipe_panel = {}

export type PipePanelSpec = {
    machine: string,
    live: { string },
    actions: { [string]: number },
    decline_protos: { string }?,
}

type Row = { value: any, min: number?, max: number?, options: { string }? }

local CONTROLLED = "lunatic/tfs:ui.pipe.controlled_elsewhere"
local CLICK = "click"

-- Remote properties an air alarm streams for every linked pipe machine.
pipe_panel.LINKED_KEYS = {
    "on",
    "whole_air",
    "filter",
    "service",
    "rate_lps",
    "floor_kpa",
    "target_kpa",
    "release_below_kpa",
    "siphon_above_kpa",
    "ratio",
    "target_k",
    "inverted",
    "line_kpa",
    "line_limit_kpa",
    "tile_kpa",
    "in_kpa",
    "out_kpa",
    "side_kpa",
    "in_k",
    "out_k",
    "powered",
    "blocked",
}

-- Bounded text actions an air alarm exposes to drive linked endpoints:
-- `<mac>/<field>` for switches, `<mac>/<field>/<arg>` for choices/dials.
local REMOTE_ACTIONS: { [string]: number } = {
    remote_toggle = 40,
    remote_choice = 64,
    remote_set = 64,
}
pipe_panel.REMOTE_ACTIONS = REMOTE_ACTIONS

local function flipped(now: { string }, key: string): { string }
    local out: { string } = {}
    local had = false
    for _, held in now do
        if held == key then
            had = true
        else
            table.insert(out, held)
        end
    end
    if not had then
        table.insert(out, key)
    end
    return out
end

local function clamp_to_row(number: number, row: Row): number
    local out = number
    if type(row.min) == "number" and out < row.min then
        out = row.min
    end
    if type(row.max) == "number" and out > row.max then
        out = row.max
    end
    return out
end

local function finite_number(text: string): number?
    local number = tonumber(text)
    if number == nil or number ~= number or math.abs(number) == math.huge then
        return nil
    end
    return number
end

-- Attach local panel opening and act handling to `behavior`.
function pipe_panel.handle(behavior: any, spec: PipePanelSpec)
    local declined: { [string]: boolean } = {}
    for _, proto in ipairs(spec.decline_protos or { "wrench" }) do
        declined[proto] = true
    end
    local view = { kind = "pipe", machine = spec.machine }
    local live: UiLiveFeed = { keys = spec.live }

    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev: any): any
        local held = ev.implement :: Handle?
        if ev.gesture ~= "primary" or (held ~= nil and held.prototype ~= nil and declined[held.prototype]) then
            return { replaced = false }
        end
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = view,
            actions = spec.actions,
            live = live,
        })
        return true
    end)

    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev: any): any
        local action = ev.action :: string
        if spec.actions[action] == nil then
            return { replaced = false }
        end
        local now = sim.property.read(ev.subject)
        if now == nil then
            return true
        end
        local controller = now.controller :: Row?
        if controller ~= nil and controller.value ~= nil then
            return { refused = CONTROLLED }
        end
        local row = now[action] :: Row?
        if row == nil then
            return true
        end
        local text = if type(ev.value) == "string" then ev.value else ""
        local values: { [string]: any } = {}
        local changes = true
        if type(row.value) == "boolean" then
            values[action] = not row.value
        elseif action == "filter" and type(row.value) == "table" then
            values.filter = flipped(row.value, text)
            changes = table.find(row.options or {}, text) ~= nil
        elseif type(row.value) == "string" then
            values[action] = text
            changes = text ~= row.value and table.find(row.options or {}, text) ~= nil
        elseif type(row.value) == "number" then
            local number = finite_number(text)
            if number == nil then
                return true
            end
            local clamped = clamp_to_row(number, row)
            values[action] = clamped
            changes = clamped ~= row.value
        else
            return true
        end
        if sim.property.set({ subject = ev.subject, values = values }) == nil and changes then
            sim.sound.play({ sound = CLICK, at = ev.at })
        end
        return true
    end)
end

-- Resolve a linked endpoint by exact address from `sim.link.recipients` and
-- apply one remote property write (`remote = true`).
function pipe_panel.remote_act(ev: any): any
    local action = ev.action :: string
    if pipe_panel.REMOTE_ACTIONS[action] == nil then
        return { replaced = false }
    end
    local raw = if type(ev.value) == "string" then ev.value else ""
    local address: string? = nil
    local field: string? = nil
    local arg: string? = nil
    if action == "remote_toggle" then
        address, field = string.match(raw, "^([^/]+)/([^/]+)$")
    else
        address, field, arg = string.match(raw, "^([^/]+)/([^/]+)/(.+)$")
    end
    if address == nil or field == nil then
        return true
    end
    local key = field :: string
    local recipients = sim.link.recipients(ev.subject)
    local target: any = nil
    for _, entry in ipairs(recipients) do
        if entry.address == address then
            target = entry.entity
            break
        end
    end
    if target == nil then
        return true
    end
    local now = sim.property.read(target)
    if now == nil then
        return true
    end
    local row = now[key] :: Row?
    if row == nil then
        return true
    end
    local values: { [string]: any } = {}
    local changes = true
    if action == "remote_toggle" then
        if type(row.value) ~= "boolean" then
            return true
        end
        values[key] = not row.value
    elseif action == "remote_choice" then
        if arg == nil then
            return true
        end
        local chosen: string = arg
        if key == "filter" and type(row.value) == "table" then
            values.filter = flipped(row.value, chosen)
            changes = table.find(row.options or {}, chosen) ~= nil
        elseif type(row.value) == "string" then
            values[key] = chosen
            changes = chosen ~= row.value and table.find(row.options or {}, chosen) ~= nil
        else
            return true
        end
    elseif action == "remote_set" then
        if arg == nil or type(row.value) ~= "number" then
            return true
        end
        local number = finite_number(arg)
        if number == nil then
            return true
        end
        local wanted = if now.whole_air ~= nil then number else clamp_to_row(number, row)
        values[key] = wanted
        changes = wanted ~= row.value
            and (type(row.min) ~= "number" or wanted >= row.min)
            and (type(row.max) ~= "number" or wanted <= row.max)
    else
        return true
    end
    if sim.property.set({ subject = target, values = values, remote = true }) == nil and changes then
        sim.sound.play({ sound = CLICK, at = ev.at })
    end
    return true
end

return pipe_panel
