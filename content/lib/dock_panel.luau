-- Pack-owned dock machine panels (`ui/documents/dock.ts`): plain vessel dock
-- (`slot`), thermostat dock (`thermostat`), pipe-backed thermostat dock
-- (`line_dock`), and substance dispenser (`mint`).
local dock = require("@lib/dock")
local native_panel = require("@lib/native_panel")
local ui_label = require("@lib/ui_label")

local dock_panel = {}

export type Mode = "slot" | "thermostat" | "line_dock" | "mint"

export type PropertyOpts = {
    parts: boolean?,
}

export type DockOpts = {
    mode: Mode,
    parts: boolean?,
    actions: { native_panel.ActionSpec }?,
}

type NumberRow = {
    value: number,
    min: number?,
    max: number?,
}

type BoolRow = {
    value: boolean,
}

type ShelfEntry = {
    key: string,
    name: string,
    rest_phase: string,
}

local SEAT = "dock"
local GAS_ESCAPES = "lunatic/tfs:lib.dock.gas_escapes"
local MAX_INLINE_SHELF = 29
-- Runtime `admit_phase_set` accepts `"suspended"` alongside the three IDL phases.
local ALL_PHASES: any = { "solid", "liquid", "gas", "suspended" }
local pending_sound_at: { [number]: TileAddress } = {}
local next_sound_token = 0

local function track_sound_at(at: TileAddress?): number?
    if at == nil then
        return nil
    end
    next_sound_token += 1
    pending_sound_at[next_sound_token] = at
    return next_sound_token
end

local function consume_sound_at(token: any): TileAddress?
    if type(token) ~= "number" then
        return nil
    end
    local at = pending_sound_at[token]
    pending_sound_at[token] = nil
    return at
end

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
-- matching `dock_panel.opener`'s empty-hand guard.
function dock_panel.open_action(): { [string]: any }
    return {
        id = "view_interface",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.view_interface",
        held = { fact = "held.present", value = "false" },
    }
end

-- Declared `properties` block for a dock machine of `mode`.
function dock_panel.properties(mode: Mode, opts: PropertyOpts?): { [string]: any }
    local props: { [string]: any } = {
        ["matter.dock"] = { read = { "panel" } },
        ["dock.vessel"] = { read = { "panel" } },
        ["dock.powered"] = { read = { "panel" } },
    }
    if mode == "thermostat" or mode == "line_dock" then
        props["thermostat.on"] = { read = { "panel", "script" }, write = { "script" } }
        props["thermostat.target_k"] = { read = { "panel", "script" }, write = { "script" } }
    end
    if mode == "line_dock" then
        props["matter.port.back"] = { read = { "panel" } }
        props.line_kpa = { read = { "panel" } }
        props.line_limit_kpa = { read = { "panel" } }
    end
    if mode == "mint" then
        props["mint.amount"] = { read = { "panel", "script" }, write = { "script" } }
        props["mint.press_mol"] = { read = { "panel", "script" } }
        props["mint.temperature_k"] = { read = { "panel", "script" } }
        props["mint.shelf"] = { read = { "panel", "script" } }
    end
    if opts ~= nil and opts.parts == true then
        props.parts = { read = { "panel", "script" } }
    end
    return props
end

local function live_keys_for(mode: Mode, has_parts: boolean): { string }
    local keys = { "matter.dock", "dock.vessel", "dock.powered" }
    if mode == "thermostat" or mode == "line_dock" then
        keys[#keys + 1] = "thermostat.on"
        keys[#keys + 1] = "thermostat.target_k"
    end
    if mode == "line_dock" then
        keys[#keys + 1] = "matter.port.back"
        keys[#keys + 1] = "line_kpa"
        keys[#keys + 1] = "line_limit_kpa"
    end
    if mode == "mint" then
        keys[#keys + 1] = "mint.amount"
        keys[#keys + 1] = "mint.press_mol"
        keys[#keys + 1] = "mint.temperature_k"
        keys[#keys + 1] = "mint.shelf"
    end
    if has_parts then
        keys[#keys + 1] = "parts"
    end
    return keys
end

local function shelf_of(now: { [string]: any }): { ShelfEntry }
    local row = now["mint.shelf"]
    if type(row) ~= "table" or type(row.value) ~= "table" then
        return {}
    end
    return row.value :: { ShelfEntry }
end

-- Build a primary-click opener for a dock machine panel.
-- Declines any held item (after `dock.insert` handles vessels) so tools and
-- analyzers fall through to their own routes.
function dock_panel.opener(opts: DockOpts): (ev: InteractionUsePayload) -> boolean
    local actions_view: { { [string]: any } }? = nil
    local base_actions: { [string]: number } = { eject = 0 }
    if opts.mode == "thermostat" or opts.mode == "line_dock" then
        base_actions.on = 0
        base_actions.temperature = 16
    elseif opts.mode == "mint" then
        base_actions.empty = 0
        base_actions.amount = 16
    end
    if opts.actions ~= nil and #opts.actions > 0 then
        local rows: { { [string]: any } } = {}
        for index, spec in opts.actions do
            local max_len = spec.max_length or 0
            base_actions[spec.key] = max_len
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

    local view: { [string]: any } = { kind = "dock", mode = opts.mode }
    if actions_view ~= nil then
        view.actions = actions_view
    end
    local live_keys = live_keys_for(opts.mode, opts.parts == true)

    return function(ev: InteractionUsePayload): boolean
        if ev.gesture ~= "primary" or ev.implement ~= nil then
            return false
        end
        local actions_map: { [string]: number } = {}
        for key, limit in base_actions do
            actions_map[key] = limit
        end
        if opts.mode == "mint" then
            local now = sim.property.read(ev.subject)
            local shelf: { ShelfEntry } = if now ~= nil then shelf_of(now) else {}
            if #shelf <= MAX_INLINE_SHELF then
                for _, entry in shelf do
                    actions_map["dispense." .. entry.key] = 0
                end
            else
                actions_map.dispense = 64
            end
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

-- Handle built-in dock acts (`eject`, `on`, `temperature`, `amount`, `empty`,
-- `dispense.<key>`, `dispense`). Returns `{ replaced = false }` for custom acts.
function dock_panel.act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local action = ev.action
    if action == "eject" then
        dock.eject(ev.subject, ev.actor)
        return true
    end

    if action == "on" then
        local now = sim.property.read(ev.subject)
        local row = if now ~= nil then (now["thermostat.on"] :: BoolRow?) else nil
        if row == nil then
            return true
        end
        if sim.property.set({ subject = ev.subject, values = { ["thermostat.on"] = not row.value } }) == nil then
            sim.sound.play({ sound = "click", at = ev.at })
        end
        return true
    end

    if action == "temperature" or action == "amount" then
        local prop_key = if action == "temperature" then "thermostat.target_k" else "mint.amount"
        local now = sim.property.read(ev.subject)
        local row = if now ~= nil then (now[prop_key] :: NumberRow?) else nil
        if row == nil then
            return true
        end
        local clamped = clamp_number(row, ev.value)
        if clamped == nil then
            return true
        end
        local changes = clamped ~= row.value
        if sim.property.set({ subject = ev.subject, values = { [prop_key] = clamped } }) == nil and changes then
            sim.sound.play({ sound = "click", at = ev.at })
        end
        return true
    end

    if action == "empty" then
        local vessel = sim.seat.contents(ev.subject, SEAT)[1]
        if vessel ~= nil and vessel.alive then
            local token = track_sound_at(ev.at)
            local refused = sim.matter.extract({
                owner = vessel,
                amount = "all",
                phases = ALL_PHASES,
                token = token,
            })
            if refused ~= nil then
                consume_sound_at(token)
            end
        end
        return true
    end

    local dispense_key: string? = nil
    if string.sub(action, 1, 9) == "dispense." then
        dispense_key = string.sub(action, 10)
    elseif action == "dispense" and type(ev.value) == "string" then
        dispense_key = ev.value
    end
    if dispense_key ~= nil then
        local vessel = sim.seat.contents(ev.subject, SEAT)[1]
        if vessel == nil or not vessel.alive then
            return true
        end
        local now = sim.property.read(ev.subject)
        if now == nil then
            return true
        end
        local found: ShelfEntry? = nil
        for _, entry in shelf_of(now) do
            if entry.key == dispense_key then
                found = entry
                break
            end
        end
        if found == nil then
            return true
        end
        local read = sim.matter_read(vessel)
        if read == nil then
            return true
        end
        if found.rest_phase == "gas" and not read.sealed then
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg(GAS_ESCAPES, {}),
            })
            return true
        end
        local press_row = now["mint.press_mol"] :: { value: number }?
        local temp_row = now["mint.temperature_k"] :: { value: number }?
        if press_row == nil or temp_row == nil then
            return true
        end
        local token = track_sound_at(ev.at)
        local refused = sim.matter.deposit({
            owner = vessel,
            substance = found.key,
            moles = press_row.value,
            temp_k = temp_row.value,
            token = token,
        })
        if refused ~= nil then
            consume_sound_at(token)
        end
        return true
    end

    return { replaced = false }
end

-- Attach dock click insertion, panel opening, built-in dock acts, and mint
-- completion sounds to `definition`.
function dock_panel.attach(definition: Definition, opts: DockOpts)
    dock.attach(definition, dock_panel.opener(opts))
    definition:handle("interaction.act", { kind = "replace", route = "act" }, dock_panel.act)
    if opts.mode == "mint" then
        definition:handle("matter.deposit.done", { kind = "react", issued_by_me = true }, function(ev)
            local at = consume_sound_at(ev.token)
            if ev.result == "done" and at ~= nil then
                sim.sound.play({ sound = "click", at = at })
            end
        end)
        definition:handle("matter.extract.done", { kind = "react", issued_by_me = true }, function(ev)
            local at = consume_sound_at(ev.token)
            if ev.result == "done" and at ~= nil then
                sim.sound.play({ sound = "click", at = at })
            end
        end)
    end
end

return dock_panel
