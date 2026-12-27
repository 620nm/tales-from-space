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

export type RemoteValue = boolean | number | string | { string }
export type RemoteRow = {
    value: RemoteValue,
    min: number?,
    max: number?,
    options: { string }?,
    names: { string }?,
}
export type RemoteKind = "toggle" | "choice" | "number"

type Row = RemoteRow

local CONTROLLED = "lunatic/tfs:ui.pipe.controlled_elsewhere"
local CLICK = "click"
local MAX_FILTER_SUBSTANCES = 16
pipe_panel.MAX_FILTER_SUBSTANCES = MAX_FILTER_SUBSTANCES

-- Explicit per-action allowlists for remote endpoint writes: read-only
-- readings (`powered`, `line_kpa`, ...) and local-only flags (`overclocked`)
-- never reach `sim.property.set`.
local REMOTE_TOGGLES: { [string]: boolean } = {
    on = true,
    whole_air = true,
    inverted = true,
}
local REMOTE_CHOICES: { [string]: boolean } = {
    filter = true,
    service = true,
}
local REMOTE_NUMBERS: { [string]: boolean } = {
    rate_lps = true,
    floor_kpa = true,
    target_kpa = true,
    release_below_kpa = true,
    siphon_above_kpa = true,
    ratio = true,
    target_k = true,
}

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
            out[#out + 1] = held
        end
    end
    if not had then
        out[#out + 1] = key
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

local function finite(value: number): boolean
    return value == value and value ~= math.huge and value ~= -math.huge
end

local function finite_number(text: string): number?
    local number = tonumber(text)
    if number == nil or not finite(number) then
        return nil
    end
    return number
end

-- Resolve one local pipe-panel action against `now`. Returns `(values, play_click)`
-- or `(nil, false)` when the input is unknown, non-finite, unchanged, or exceeds
-- the 16-substance filter cap (never faulting or spamming refusals).
local function resolve_local_write(
    action: string,
    text: string,
    now: { [string]: any }
): ({ [string]: any }?, boolean)
    local row = now[action] :: Row?
    if row == nil then
        return nil, false
    end
    if type(row.value) == "boolean" then
        return { [action] = not row.value }, true
    elseif action == "filter" and type(row.value) == "table" then
        if row.options == nil or table.find(row.options, text) == nil then
            return nil, false
        end
        local next_filter = flipped(row.value, text)
        if #next_filter > MAX_FILTER_SUBSTANCES then
            return nil, false
        end
        return { filter = next_filter }, true
    elseif type(row.value) == "string" then
        if text == row.value or row.options == nil or table.find(row.options, text) == nil then
            return nil, false
        end
        return { [action] = text }, true
    elseif type(row.value) == "number" then
        local number = finite_number(text)
        if number == nil then
            return nil, false
        end
        local clamped = clamp_to_row(number, row)
        return { [action] = clamped }, clamped ~= row.value
    end
    return nil, false
end
pipe_panel.resolve_local_write = resolve_local_write

-- Resolve one remote console action against an allowlisted remote key and `now`.
-- Returns `(values, play_click)` or `(nil, false)` on any forged key, unknown
-- option, non-finite number, or >16 filter selection.
local function resolve_remote_write(
    action: string,
    key: string,
    arg: string?,
    now: { [string]: any }
): ({ [string]: any }?, boolean)
    local row = now[key] :: Row?
    if row == nil then
        return nil, false
    end
    if action == "remote_toggle" then
        if not REMOTE_TOGGLES[key] or type(row.value) ~= "boolean" then
            return nil, false
        end
        return { [key] = not row.value }, true
    elseif action == "remote_choice" then
        if not REMOTE_CHOICES[key] or arg == nil then
            return nil, false
        end
        local chosen: string = arg
        if key == "filter" and type(row.value) == "table" then
            if row.options == nil or table.find(row.options, chosen) == nil then
                return nil, false
            end
            local next_filter = flipped(row.value, chosen)
            if #next_filter > MAX_FILTER_SUBSTANCES then
                return nil, false
            end
            return { filter = next_filter }, true
        elseif type(row.value) == "string" then
            if chosen == row.value or row.options == nil or table.find(row.options, chosen) == nil then
                return nil, false
            end
            return { [key] = chosen }, true
        end
        return nil, false
    elseif action == "remote_set" then
        if not REMOTE_NUMBERS[key] or arg == nil or type(row.value) ~= "number" then
            return nil, false
        end
        local number = finite_number(arg)
        if number == nil then
            return nil, false
        end
        local wanted = clamp_to_row(number, row)
        return { [key] = wanted }, wanted ~= row.value
    end
    return nil, false
end
pipe_panel.resolve_remote_write = resolve_remote_write

-- Reads declared linked properties without assuming every endpoint has every key.
function pipe_panel.remote_read(target: Handle): { [string]: RemoteRow }?
    if not target.alive then
        return nil
    end
    local declared = sim.property.read(target)
    if declared == nil then
        return nil
    end
    local rows: { [string]: RemoteRow } = {}
    for _, key in pipe_panel.LINKED_KEYS do
        local row = declared[key]
        if row ~= nil then
            rows[key] = row :: RemoteRow
        end
    end
    return rows
end

-- Returns the existing remote write policy for a declared field.
function pipe_panel.remote_kind(key: string): RemoteKind?
    if REMOTE_TOGGLES[key] then
        return "toggle"
    elseif REMOTE_CHOICES[key] then
        return "choice"
    elseif REMOTE_NUMBERS[key] then
        return "number"
    end
    return nil
end

-- Resolves and applies a remote write from a fresh snapshot local to this module.
local function write_remote_from_read(
    target: Handle,
    action: string,
    key: string,
    arg: string?,
    now: { [string]: RemoteRow }?
): (boolean, boolean)
    if now == nil then
        return false, false
    end
    local values, changes = resolve_remote_write(action, key, arg, now)
    if values == nil then
        return false, false
    end
    return sim.property.set({ subject = target, values = values, remote = true }) == nil, changes
end

function pipe_panel.write_remote(
    target: Handle,
    action: string,
    key: string,
    arg: string?
): (boolean, boolean)
    if not target.alive or REMOTE_ACTIONS[action] == nil then
        return false, false
    end
    if
        (action == "remote_toggle" and not REMOTE_TOGGLES[key])
        or (action == "remote_choice" and not REMOTE_CHOICES[key])
        or (action == "remote_set" and not REMOTE_NUMBERS[key])
    then
        return false, false
    end
    return write_remote_from_read(target, action, key, arg, pipe_panel.remote_read(target))
end

-- A repeated add or remove must not toggle the option back.
function pipe_panel.set_remote_filter(target: Handle, key: string, selected: boolean): (boolean, boolean)
    local now = pipe_panel.remote_read(target)
    local row = if now ~= nil then now.filter else nil
    if row == nil or type(row.value) ~= "table" or (table.find(row.value, key) ~= nil) == selected then
        return false, false
    end
    return write_remote_from_read(target, "remote_choice", "filter", key, now)
end

-- Step a bounded numeric control from one fresh declaration-safe snapshot.
function pipe_panel.write_remote_step(
    target: Handle,
    key: string,
    direction: string,
    step: number
): (boolean, boolean)
    if not REMOTE_NUMBERS[key] or (direction ~= "up" and direction ~= "down") or step <= 0 or not finite(step) then
        return false, false
    end
    local now = pipe_panel.remote_read(target)
    local row = if now ~= nil then now[key] else nil
    if row == nil then
        return false, false
    end
    local current = row.value
    local minimum = row.min
    local maximum = row.max
    if
        type(current) ~= "number"
        or not finite(current)
        or minimum == nil
        or maximum == nil
        or type(minimum) ~= "number"
        or type(maximum) ~= "number"
        or not finite(minimum)
        or not finite(maximum)
    then
        return false, false
    end
    local next_value = current
    if direction == "up" then
        if current >= maximum then
            return false, false
        end
        next_value = if current + step > maximum then maximum else current + step
    else
        if current <= minimum then
            return false, false
        end
        next_value = if current - step < minimum then minimum else current - step
    end
    return write_remote_from_read(target, "remote_set", key, tostring(next_value), now)
end

-- Return a `interaction.use` opener callback suitable for `pipe_alternate.attach`'s `on_other`.
function pipe_panel.opener(spec: PipePanelSpec): (InteractionUsePayload) -> boolean
    local declined: { [string]: boolean } = {}
    for _, proto in spec.decline_protos or { "wrench" } do
        declined[proto] = true
    end
    local view = { kind = "pipe", machine = spec.machine }
    local live: UiLiveFeed = { keys = spec.live }

    return function(ev: InteractionUsePayload): boolean
        local held = ev.implement
        if ev.gesture ~= "primary" or (held ~= nil and held.prototype ~= nil and declined[held.prototype]) then
            return false
        end
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = view,
            actions = spec.actions,
            live = live,
        })
        return true
    end
end

-- Attach local panel act handling to `behavior`.
function pipe_panel.handle_acts(behavior: any, spec: PipePanelSpec)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev: any): any
        local action = ev.action :: string
        if spec.actions[action] == nil then
            return { replaced = false }
        end
        local now = sim.property.read(ev.subject, { "controller", action })
        if now == nil then
            return true
        end
        local controller = now.controller :: Row?
        if controller ~= nil and controller.value ~= nil then
            return { refused = CONTROLLED }
        end
        local text = if type(ev.value) == "string" then ev.value else ""
        local values, changes = resolve_local_write(action, text, now)
        if values == nil then
            return true
        end
        if sim.property.set({ subject = ev.subject, values = values }) == nil and changes then
            sim.sound.play({ sound = CLICK, at = ev.at })
        end
        return true
    end)
end

-- Attach local panel opening and act handling to `behavior`.
function pipe_panel.handle(behavior: any, spec: PipePanelSpec)
    local open = pipe_panel.opener(spec)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev: any): any
        if open(ev) then
            return true
        end
        return { replaced = false }
    end)
    pipe_panel.handle_acts(behavior, spec)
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
    for _, entry in recipients do
        if entry.address == address then
            target = entry.entity
            break
        end
    end
    if target == nil then
        return true
    end
    local wrote, changes = pipe_panel.write_remote(target, action, key, arg)
    if wrote and changes then
        sim.sound.play({ sound = CLICK, at = ev.at })
    end
    return true
end

return pipe_panel
