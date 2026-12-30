-- Shared script panel handler for power bridges (SMES, gravity battery,
-- area power boxes): opens a script document (or a combined native+script document
-- when `include_native` names modules) streaming declared live power properties
-- and writes controls through `sim.property.set`.
local power_panel = {}

export type Config = {
    gates: boolean?,
    throttles: boolean?,
    gravity_controls: boolean?,
    parts: boolean?,
    -- The owner's native modules in this window. It opens to a bare hand, lock or
    -- no lock, so `files` and `editor` are never among them.
    include_native: { string }?,
    empty_hand_only: boolean?,
    -- Asked first about every click; a non-nil answer is the handler's.
    on_use: ((ev: any) -> any)?,
    on_open: ((ev: any) -> ())?,
    on_act: ((ev: any) -> (boolean | { replaced: boolean })?)?,
    -- Optional extra fields merged onto `{ kind = "power", ... }` on open/refresh.
    extra_view: ((subject: Handle) -> { [string]: any }?)?,
    -- Notified whenever a player submits a panel action (touch attribution).
    on_touch: ((ev: any) -> ())?,
}

export type Row = { value: any, min: number?, max: number? }

local PORT_MODES: { [string]: boolean } = {
    ignore = true,
    input = true,
    output = true,
    bidirectional = true,
}

local FIXED_READ_KEYS: { [string]: { string } } = {
    gates_master = { "gates.master" },
    input_on = { "input_on" },
    output_on = { "output_on" },
    input_limit_w = { "input_limit_w" },
    output_limit_w = { "output_limit_w" },
}

local BASE_LIVE: { string } = {
    "store.charge_j",
    "store.capacity_j",
    "store.level",
    "store.state",
    "store.unlimited",
    "store.took",
    "store.gave",
    "store.fed",
    "store.on_reserve",
    "ports",
}

local function live_keys(cfg: Config): { string }
    local keys: { string } = {}
    for _, key in BASE_LIVE do
        keys[#keys + 1] = key
    end
    if cfg.gates then
        keys[#keys + 1] = "gates.master"
        keys[#keys + 1] = "gates.delivering"
        keys[#keys + 1] = "gates.tripped"
    end
    if cfg.throttles then
        keys[#keys + 1] = "input_on"
        keys[#keys + 1] = "output_on"
        keys[#keys + 1] = "input_limit_w"
        keys[#keys + 1] = "output_limit_w"
    end
    if cfg.gravity_controls then
        keys[#keys + 1] = "internal_load"
        keys[#keys + 1] = "internal_load.supplied"
        keys[#keys + 1] = "gravity_source.on"
        keys[#keys + 1] = "gravity_source.effective"
    end
    if cfg.parts then
        keys[#keys + 1] = "parts"
    end
    return keys
end

local function action_map(cfg: Config): { [string]: number }
    local actions: { [string]: number } = {
        port_mode = 24,
    }
    if cfg.gates then
        actions.gates_master = 0
        actions.port_reserve = 8
    end
    if cfg.throttles then
        actions.input_on = 0
        actions.output_on = 0
        actions.input_limit_w = 16
        actions.output_limit_w = 16
    end
    if cfg.gravity_controls then
        actions.start = 0
        actions.stop = 0
    end
    return actions
end

local function is_finite(value: number): boolean
    return value == value and value ~= math.huge and value ~= -math.huge
end

-- Map one panel action and client-supplied text onto a `sim.property.set`
-- values table using the requested rows. Dynamic port keys use the full snapshot.
-- Undeclared, non-canonical, unwired, or invalid inputs resolve to `nil`.
local function resolve_act(
    cfg: Config,
    action: string,
    text: string,
    now: { [string]: Row }
): { [string]: any }?
    if cfg.gates and action == "gates_master" then
        local key = FIXED_READ_KEYS.gates_master[1]
        local row = now[key]
        if row ~= nil then
            return { [key] = not row.value }
        end
    elseif cfg.throttles and (action == "input_on" or action == "output_on") then
        local key = FIXED_READ_KEYS[action][1]
        local row = now[key]
        if row ~= nil then
            return { [key] = not row.value }
        end
    elseif cfg.throttles and (action == "input_limit_w" or action == "output_limit_w") then
        local key = FIXED_READ_KEYS[action][1]
        local row = now[key]
        if row ~= nil then
            local wanted: number? = if text == "min"
                then (row.min or 0)
                elseif text == "max" then row.max
                else tonumber(text)
            if wanted ~= nil and is_finite(wanted) then
                return { [key] = wanted }
            end
        end
    elseif action == "port_mode" then
        local cell, layer, mode = string.match(text, "^(%d+)%.(%d+):([a-z]+)$")
        if cell ~= nil and layer ~= nil and mode ~= nil and PORT_MODES[mode] then
            local key = "ports." .. cell .. "." .. layer .. ".mode"
            local row = now[key]
            if row ~= nil and row.value ~= mode then
                return { [key] = mode }
            end
        end
    elseif cfg.gates and action == "port_reserve" then
        local cell, layer = string.match(text, "^(%d+)%.(%d+)$")
        if cell ~= nil and layer ~= nil then
            local key = "ports." .. cell .. "." .. layer .. ".reserve"
            local row = now[key]
            if row ~= nil then
                return { [key] = not row.value }
            end
        end
    end
    return nil
end
power_panel.resolve_act = resolve_act

local function build_view(subject: Handle, cfg: Config): { [string]: any }
    local view: { [string]: any } = { kind = "power" }
    if cfg.gravity_controls then
        view.gravity_controls = true
    end
    if cfg.extra_view ~= nil then
        local extras = cfg.extra_view(subject)
        if extras ~= nil then
            for key, value in extras do
                view[key] = value
            end
        end
    end
    return view
end
power_panel.build_view = build_view

-- Push refreshed `extra_view` fields to every open viewer while keeping the
-- existing native live property subscriptions intact.
function power_panel.refresh(subject: Handle, cfg: Config): ()
    ui.update_all({
        owner = subject,
        view = build_view(subject, cfg),
        actions = action_map(cfg),
        include_native = cfg.include_native,
    })
end

-- Attach `interaction.use` and `interaction.act` handlers to `behavior`.
function power_panel.handle(behavior: any, cfg: Config): ()
    local keys = live_keys(cfg)
    local actions = action_map(cfg)

    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev: any): any
        if cfg.on_use ~= nil then
            local answer = cfg.on_use(ev)
            if answer ~= nil then
                return answer
            end
        end
        if ev.gesture ~= "primary" then
            return { replaced = false }
        end
        if cfg.empty_hand_only and ev.implement ~= nil then
            return { replaced = false }
        end
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = build_view(ev.subject, cfg),
            actions = actions,
            live = { keys = keys },
            include_native = cfg.include_native,
        })
        if cfg.on_open ~= nil then
            cfg.on_open(ev)
        end
        return true
    end)

    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev: any): any
        local action = ev.action :: string
        if actions[action] ~= nil then
            if cfg.gravity_controls and (action == "start" or action == "stop") then
                if cfg.on_touch ~= nil then
                    cfg.on_touch(ev)
                end
                if cfg.on_act ~= nil then
                    local res = cfg.on_act(ev)
                    if res ~= nil then
                        return res
                    end
                end
                return { replaced = false }
            end
            local now = sim.property.read(ev.subject, FIXED_READ_KEYS[action]) :: { [string]: Row }?
            if now ~= nil then
                local text = if type(ev.value) == "string" then ev.value else ""
                local values = resolve_act(cfg, action, text, now)
                if values ~= nil then
                    if cfg.on_touch ~= nil then
                        cfg.on_touch(ev)
                    end
                    sim.property.set({ subject = ev.subject, values = values })
                end
            end
            return true
        end
        if cfg.on_act ~= nil then
            local res = cfg.on_act(ev)
            if res ~= nil then
                return res
            end
        end
        return { replaced = false }
    end)
end

return power_panel
