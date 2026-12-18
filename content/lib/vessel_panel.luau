-- Pack-owned vessel and meter inspector panels (`ui/documents/vessel.ts`):
-- portable canisters (gas and liquid dewar), stationary tanks (with optional
-- pack actions), portable held-tank properties, and pipe flow meters.
local native_panel = require("@lib/native_panel")
local ui_label = require("@lib/ui_label")

local vessel_panel = {}

export type CanisterOpts = {
    liquid: boolean?,
}

export type TankOpts = {
    actions: { native_panel.ActionSpec }?,
    extra_live: { string }?,
}

type NumberRow = {
    value: number,
    min: number?,
    max: number?,
}

type BoolRow = {
    value: boolean,
}

local GAS_CANISTER_LIVE = {
    "matter.holder",
    "valve_open",
    "release_kpa",
    "holding_kpa",
    "rated_kpa",
    "band",
    "port_connected",
    "ruptured",
    "unlimited",
}

local LIQUID_CANISTER_LIVE = {
    "matter.holder",
    "valve_open",
    "rate_lps",
    "relief_kpa",
    "holding_kpa",
    "rated_kpa",
    "band",
    "port_connected",
    "ruptured",
    "unlimited",
}

local TANK_LIVE = {
    "matter.holder",
    "holding_kpa",
    "rated_kpa",
    "unlimited",
}

local METER_LIVE = {
    "matter.meter",
    "meter.connected",
    "meter.dial_percent",
}

local GAS_CANISTER_ACTIONS: { [string]: number } = {
    open = 0,
    release_kpa = 16,
}

local LIQUID_CANISTER_ACTIONS: { [string]: number } = {
    open = 0,
    rate_lps = 16,
}

local function clamp_number(row: NumberRow, raw: unknown): number?
    local typed = if type(raw) == "string" then tonumber(raw) else nil
    if typed == nil or typed ~= typed or typed == math.huge or typed == -math.huge then
        return nil
    end
    local clamped = typed
    if row.min ~= nil and clamped < row.min then
        clamped = row.min
    end
    if row.max ~= nil and clamped > row.max then
        clamped = row.max
    end
    return clamped
end

-- Receiver action row advertising "View interface" on empty-hand primary click,
-- matching `vessel_panel`'s empty-hand openers.
function vessel_panel.open_action(): { [string]: any }
    return {
        id = "view_interface",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.view_interface",
        held = { fact = "held.present", value = "false" },
    }
end

-- Declared `properties` block for a portable gas canister or liquid dewar.
function vessel_panel.canister_properties(liquid: boolean?): { [string]: any }
    local props: { [string]: any } = {
        ["matter.holder"] = { read = { "panel" } },
        valve_open = { read = { "panel", "script" }, write = { "script" } },
        holding_kpa = { read = { "panel" } },
        rated_kpa = { read = { "panel" } },
        band = { read = { "panel" } },
        port_connected = { read = { "panel" } },
        ruptured = { read = { "panel", "script" } },
        unlimited = { read = { "panel" } },
    }
    if liquid == true then
        props.rate_lps = { read = { "panel", "script" }, write = { "script" } }
        props.relief_kpa = { read = { "panel" } }
    else
        props.release_kpa = { read = { "panel", "script" }, write = { "script" } }
    end
    return props
end

-- Declared `properties` block for a stationary tank or chamber reservoir.
function vessel_panel.tank_properties(extra: { [string]: any }?): { [string]: any }
    local props: { [string]: any } = {
        ["matter.holder"] = { read = { "panel" } },
        holding_kpa = { read = { "panel" } },
        rated_kpa = { read = { "panel" } },
        unlimited = { read = { "panel" } },
    }
    if extra ~= nil then
        for key, value in extra do
            props[key] = value
        end
    end
    return props
end

-- Declared `properties` block for a portable breathing tank item.
function vessel_panel.held_tank_properties(): { [string]: any }
    return {
        ["matter.holder"] = { read = { "panel" } },
        ["tank.release_kpa"] = { read = { "panel", "script" }, write = { "script" } },
    }
end

-- Declared `properties` block for a pipe flow meter.
function vessel_panel.meter_properties(): { [string]: any }
    return {
        ["matter.meter"] = { read = { "panel" } },
        ["meter.connected"] = { read = { "panel", "script" } },
        ["meter.dial_percent"] = { read = { "panel" } },
    }
end

-- Build a primary-click opener for a portable canister or liquid dewar.
-- Declines any held item so tools, analyzers, and vessel draws run first.
function vessel_panel.canister_opener(opts: CanisterOpts?): (ev: InteractionUsePayload) -> boolean
    local liquid = if opts ~= nil then opts.liquid == true else false
    local live_keys = if liquid then LIQUID_CANISTER_LIVE else GAS_CANISTER_LIVE
    local actions_map = if liquid then LIQUID_CANISTER_ACTIONS else GAS_CANISTER_ACTIONS
    local view: JsonObjectInput = { kind = "canister", liquid = liquid }

    return function(ev: InteractionUsePayload): boolean
        if ev.gesture ~= "primary" or ev.implement ~= nil then
            return false
        end
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = view,
            actions = actions_map,
            live = { keys = live_keys },
        })
        return true
    end
end

-- Handle canister panel acts (`open`, `release_kpa`, `rate_lps`).
function vessel_panel.canister_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local action = ev.action
    if action ~= "open" and action ~= "release_kpa" and action ~= "rate_lps" then
        return { replaced = false }
    end
    local now = sim.property.read(ev.subject)
    if now == nil then
        return true
    end
    local ruptured = now.ruptured :: BoolRow?
    if ruptured ~= nil and ruptured.value == true then
        return true
    end
    if action == "open" then
        local valve = now.valve_open :: BoolRow?
        if valve == nil then
            return true
        end
        local next_open = not valve.value
        if sim.property.set({ subject = ev.subject, values = { valve_open = next_open } }) == nil then
            sim.sound.play({ sound = if next_open then "hiss" else "click", at = ev.at })
        end
        return true
    end
    local row = now[action] :: NumberRow?
    if row == nil then
        return true
    end
    local clamped = clamp_number(row, ev.value)
    if clamped == nil then
        return true
    end
    local changes = clamped ~= row.value
    if sim.property.set({ subject = ev.subject, values = { [action] = clamped } }) == nil and changes then
        sim.sound.play({ sound = "click", at = ev.at })
    end
    return true
end

-- Attach canister panel open and act handlers to `definition`.
function vessel_panel.attach_canister(definition: Definition, opts: CanisterOpts?)
    local open = vessel_panel.canister_opener(opts)
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if open(ev) then
                return true
            end
            return { replaced = false }
        end
    )
    definition:handle("interaction.act", { kind = "replace", route = "act" }, vessel_panel.canister_act)
end

-- Build a primary-click opener for a stationary tank or chamber reservoir.
-- Declines any held item so tools, analyzers, and multitools run first.
function vessel_panel.tank_opener(opts: TankOpts?): (ev: InteractionUsePayload) -> boolean
    local actions_view: { { [string]: any } }? = nil
    local actions_map: { [string]: number } = {}
    if opts ~= nil and opts.actions ~= nil and #opts.actions > 0 then
        local rows: { { [string]: any } } = {}
        for index, spec in opts.actions do
            local max_len = spec.max_length or 0
            actions_map[spec.key] = max_len
            local row: { [string]: any } = {
                key = spec.key,
                label = ui_label.pack(spec.label),
            }
            if spec.input_label ~= nil then
                row.input_label = ui_label.pack(spec.input_label)
                row.max_length = max_len
            end
            rows[index] = row
        end
        actions_view = rows
    end
    local live_keys: { string } = TANK_LIVE
    if opts ~= nil and opts.extra_live ~= nil and #opts.extra_live > 0 then
        live_keys = table.clone(TANK_LIVE)
        for _, key in opts.extra_live do
            live_keys[#live_keys + 1] = key
        end
    end
    local view: { [string]: any } = { kind = "tank" }
    if actions_view ~= nil then
        view.actions = actions_view
    end

    return function(ev: InteractionUsePayload): boolean
        if ev.gesture ~= "primary" or ev.implement ~= nil then
            return false
        end
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = view,
            actions = actions_map,
            live = { keys = live_keys },
        })
        return true
    end
end

-- Attach stationary-tank panel opening (and optional custom actions) to `definition`.
function vessel_panel.attach_tank(definition: Definition, opts: TankOpts?)
    local open = vessel_panel.tank_opener(opts)
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if open(ev) then
                return true
            end
            return { replaced = false }
        end
    )
end

-- Attach pipe-meter panel opening to `definition`.
-- Disconnected meters decline so the engine's blind chat reading still answers.
function vessel_panel.attach_meter(definition: Definition)
    local view: JsonObjectInput = { kind = "meter" }
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if ev.gesture ~= "primary" or ev.implement ~= nil then
                return { replaced = false }
            end
            local now = sim.property.read(ev.subject)
            local connected = if now ~= nil then (now["meter.connected"] :: BoolRow?) else nil
            if connected == nil or connected.value ~= true then
                return { replaced = false }
            end
            ui.open({
                viewer = ev.actor,
                owner = ev.subject,
                view = view,
                actions = {},
                live = { keys = METER_LIVE },
            })
            return true
        end
    )
end

return vessel_panel
