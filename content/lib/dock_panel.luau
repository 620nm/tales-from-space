-- Pack-owned dock machine panels (`ui/documents/dock.ts`): plain vessel dock
-- (`slot`), thermostat dock (`thermostat`), pipe-backed thermostat dock
-- (`line_dock`), thermostat over the machine's own contents between an inlet
-- and an outlet pipe (`flow_dock`), and substance dispenser (`mint`).
local dock = require("@lib/dock")
local dock_thermostat = require("@lib/dock_thermostat")
local native_panel = require("@lib/native_panel")
local ui_label = require("@lib/ui_label")

local dock_panel = {}

export type Mode = "slot" | "thermostat" | "line_dock" | "flow_dock" | "mint"

export type PropertyOpts = {
    parts: boolean?,
}

export type ShelfEntry = {
    key: string,
    name: string,
    rest_phase: string,
}

export type MintOpts = {
    dispense_mol: number,
    dispense_min: number,
    dispense_max: number,
    dispense_step: number,
    temperature_k: number,
    shelf: { ShelfEntry },
}

export type DockOpts = {
    mode: Mode,
    parts: boolean?,
    actions: { native_panel.ActionSpec }?,
    thermostat: dock_thermostat.ThermostatOpts?,
    mint: MintOpts?,
    on_parts_refresh: ((ev: PartsRefreshDonePayload) -> ())?,
    -- False makes the machine decline its dock clicks and ignore its panel.
    intact: ((machine: Handle) -> boolean)?,
    -- Runs before the eject button hands the vessel out.
    on_eject: ((machine: Handle) -> ())?,
    -- Answers one of `actions`; whether the press is spent.
    on_action: ((ev: InteractionActPayload) -> boolean)?,
    -- The condition word a `flow_dock` panel shows (`module.flow_dock.status.*`).
    status: ((machine: Handle) -> string)?,
}

type ViewOverrides = {
    on: boolean?,
    target_k: number?,
    amount: number?,
    status: string?,
}

local SEAT = "dock"
local AMOUNT_FIELD = "lunatic/tfs:dock_amount"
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

local function has_thermostat(mode: Mode): boolean
    return mode == "thermostat" or mode == "line_dock" or mode == "flow_dock"
end

local function mint_bounds(
    machine: Handle,
    mint: MintOpts,
    has_parts: boolean?
): (number, number, number)
    local scales = dock_thermostat.read_scales(machine, has_parts)
    local min_mol = dock_thermostat.scale_knob(scales, "mint_min", mint.dispense_min)
    local max_mol = math.max(min_mol, dock_thermostat.scale_knob(scales, "mint_max", mint.dispense_max))
    local step_mol = dock_thermostat.scale_knob(scales, "mint_step", mint.dispense_step)
    return min_mol, max_mol, step_mol
end

local function mint_amount(machine: Handle, mint: MintOpts, has_parts: boolean?): number
    local stored = sim.field.get(machine, AMOUNT_FIELD)
    local base = if type(stored) == "number" then stored else mint.dispense_mol
    local min_mol, max_mol = mint_bounds(machine, mint, has_parts)
    return math.clamp(base, min_mol, max_mol)
end

local function mint_press_mol(machine: Handle, mint: MintOpts, has_parts: boolean?): number
    local scales = dock_thermostat.read_scales(machine, has_parts)
    local min_mol, max_mol = mint_bounds(machine, mint, has_parts)
    local stored = sim.field.get(machine, AMOUNT_FIELD)
    local base = if type(stored) == "number" then stored else mint.dispense_mol
    local scaled = dock_thermostat.scale_knob(scales, "mint_mol", base)
    return math.clamp(scaled, min_mol, max_mol)
end

local function build_action_specs(
    opts: DockOpts
): ({ [string]: number }, { { [string]: any } }?)
    local base_actions: { [string]: number } = { eject = 0 }
    if has_thermostat(opts.mode) then
        base_actions.on = 0
        base_actions.temperature = 16
    elseif opts.mode == "mint" then
        base_actions.empty = 0
        base_actions.amount = 16
        if opts.mint ~= nil then
            if #opts.mint.shelf <= MAX_INLINE_SHELF then
                for _, entry in opts.mint.shelf do
                    base_actions["dispense." .. entry.key] = 0
                end
            else
                base_actions.dispense = 64
            end
        end
    end
    local actions_view: { { [string]: any } }? = nil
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
    return base_actions, actions_view
end

local function build_view(
    machine: Handle,
    opts: DockOpts,
    actions_view: { { [string]: any } }?,
    overrides: ViewOverrides?
): { [string]: any }
    local view: { [string]: any } = { kind = "dock", mode = opts.mode }
    if actions_view ~= nil then
        view.actions = actions_view
    end
    if has_thermostat(opts.mode) and opts.thermostat ~= nil then
        local on = if overrides ~= nil and overrides.on ~= nil
            then overrides.on
            else dock_thermostat.is_on(machine, opts.thermostat)
        view.on = on
        view.target_k = dock_thermostat.dial_view(
            machine,
            opts.thermostat,
            if overrides ~= nil then overrides.target_k else nil
        )
    elseif opts.mode == "mint" and opts.mint ~= nil then
        local min_mol, max_mol, step_mol = mint_bounds(machine, opts.mint, opts.parts)
        local amount = if overrides ~= nil and overrides.amount ~= nil
            then math.clamp(overrides.amount, min_mol, max_mol)
            else mint_amount(machine, opts.mint, opts.parts)
        view.amount = {
            value = amount,
            min = min_mol,
            max = max_mol,
            step = step_mol,
            decimals = 3,
        }
        view.shelf = opts.mint.shelf
    end
    if opts.mode == "flow_dock" then
        view.status = if overrides ~= nil and overrides.status ~= nil
            then overrides.status
            elseif opts.status ~= nil then opts.status(machine)
            else nil
    end
    return view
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
        ["dock.powered"] = { read = { "panel", "script" } },
    }
    if mode == "line_dock" then
        props.on = { read = { "panel", "script" }, write = { "script" } }
        props["matter.port.back"] = { read = { "panel" } }
        props.line_kpa = { read = { "panel" } }
        props.line_limit_kpa = { read = { "panel" } }
    elseif mode == "flow_dock" then
        props.on = { read = { "panel", "script" }, write = { "script" } }
        props["matter.holder"] = { read = { "panel" } }
        props.inverted = { read = { "panel", "script" }, write = { "script" } }
        props.in_kpa = { read = { "panel", "script" } }
        props.out_kpa = { read = { "panel", "script" } }
    end
    if opts ~= nil and opts.parts == true then
        props.parts = { read = { "panel", "script" } }
        props["parts.scale"] = { read = { "script" } }
    end
    return props
end

local function live_keys_for(mode: Mode, has_parts: boolean): { string }
    local keys = { "matter.dock", "dock.vessel", "dock.powered" }
    if mode == "line_dock" then
        keys[#keys + 1] = "on"
        keys[#keys + 1] = "matter.port.back"
        keys[#keys + 1] = "line_kpa"
        keys[#keys + 1] = "line_limit_kpa"
    elseif mode == "flow_dock" then
        keys[#keys + 1] = "on"
        keys[#keys + 1] = "matter.holder"
        keys[#keys + 1] = "inverted"
        keys[#keys + 1] = "in_kpa"
        keys[#keys + 1] = "out_kpa"
    end
    if has_parts then
        keys[#keys + 1] = "parts"
    end
    return keys
end

-- Build a primary-click opener for a dock machine panel.
-- Declines any held item (after `dock.insert` handles vessels) so tools and
-- analyzers fall through to their own routes.
function dock_panel.opener(opts: DockOpts): (ev: InteractionUsePayload) -> boolean
    local base_actions, actions_view = build_action_specs(opts)
    local live_keys = live_keys_for(opts.mode, opts.parts == true)

    return function(ev: InteractionUsePayload): boolean
        if ev.gesture ~= "primary" or ev.implement ~= nil then
            return false
        end
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = build_view(ev.subject, opts, actions_view, nil),
            actions = base_actions,
            live = { keys = live_keys },
        })
        return true
    end
end

-- Handle built-in dock acts (`eject`, `on`, `temperature`, `amount`, `empty`,
-- `dispense.<key>`, `dispense`). Returns `{ replaced = false }` for custom acts.
function dock_panel.act(
    ev: InteractionActPayload,
    opts: DockOpts?
): boolean | { replaced: boolean }
    local action = ev.action
    if opts ~= nil and opts.intact ~= nil and not opts.intact(ev.subject) then
        return true
    end
    if action == "eject" then
        if opts ~= nil and opts.on_eject ~= nil then
            opts.on_eject(ev.subject)
        end
        dock.eject(ev.subject, ev.actor)
        return true
    end

    if opts == nil then
        return { replaced = false }
    end

    local base_actions, actions_view = build_action_specs(opts)

    if action == "on" and opts.thermostat ~= nil then
        local next_on = dock_thermostat.toggle(ev.subject, opts.thermostat, ev.at)
        ui.update_all({
            owner = ev.subject,
            view = build_view(ev.subject, opts, actions_view, { on = next_on }),
            actions = base_actions,
        })
        return true
    end

    if action == "temperature" and opts.thermostat ~= nil then
        local clamped =
            dock_thermostat.set_temperature(ev.subject, opts.thermostat, ev.value, ev.at)
        if clamped ~= nil then
            ui.update_all({
                owner = ev.subject,
                view = build_view(ev.subject, opts, actions_view, { target_k = clamped }),
                actions = base_actions,
            })
        end
        return true
    end

    if action == "amount" and opts.mint ~= nil then
        local typed = if type(ev.value) == "string" then tonumber(ev.value) else nil
        if typed == nil or typed ~= typed or typed == math.huge or typed == -math.huge then
            return true
        end
        local min_mol, max_mol = mint_bounds(ev.subject, opts.mint, opts.parts)
        local current = mint_amount(ev.subject, opts.mint, opts.parts)
        local clamped = math.clamp(typed, min_mol, max_mol)
        sim.field.set({ entity = ev.subject, key = AMOUNT_FIELD, value = clamped })
        if clamped ~= current and ev.at ~= nil then
            sim.sound.play({ sound = "click", at = ev.at })
        end
        ui.update_all({
            owner = ev.subject,
            view = build_view(ev.subject, opts, actions_view, { amount = clamped }),
            actions = base_actions,
        })
        return true
    end

    if action == "empty" and opts.mode == "mint" then
        if not dock_thermostat.is_powered(ev.subject) then
            return true
        end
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

    if opts.mint ~= nil then
        local dispense_key: string? = nil
        if string.sub(action, 1, 9) == "dispense." then
            dispense_key = string.sub(action, 10)
        elseif action == "dispense" and type(ev.value) == "string" then
            dispense_key = ev.value
        end
        if dispense_key ~= nil then
            if not dock_thermostat.is_powered(ev.subject) then
                return true
            end
            local vessel = sim.seat.contents(ev.subject, SEAT)[1]
            if vessel == nil or not vessel.alive then
                return true
            end
            local found: ShelfEntry? = nil
            for _, entry in opts.mint.shelf do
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
            local token = track_sound_at(ev.at)
            local refused = sim.matter.deposit({
                owner = vessel,
                substance = found.key,
                moles = mint_press_mol(ev.subject, opts.mint, opts.parts),
                temp_k = opts.mint.temperature_k,
                token = token,
            })
            if refused ~= nil then
                consume_sound_at(token)
            end
            return true
        end
    end

    if opts.on_action ~= nil and opts.on_action(ev) then
        return true
    end
    return { replaced = false }
end

-- Redraws every open panel of `machine`, with a condition its state does not
-- show yet.
function dock_panel.refresh(machine: Handle, opts: DockOpts, status: string?): ()
    local base_actions, actions_view = build_action_specs(opts)
    ui.update_all({
        owner = machine,
        view = build_view(machine, opts, actions_view, { status = status }),
        actions = base_actions,
    })
end

-- Attach dock click insertion, panel opening, built-in dock acts, appearance
-- syncing, part-refresh panel updates, and mint completion sounds to `definition`.
function dock_panel.attach(definition: Definition, opts: DockOpts)
    local base_actions, actions_view = build_action_specs(opts)
    dock.attach(definition, dock_panel.opener(opts), opts.intact)
    definition:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        return dock_panel.act(ev, opts)
    end)
    if opts.thermostat ~= nil then
        local thermostat = opts.thermostat
        definition:handle(
            "entity.transfer.done",
            { kind = "react", issued_by_me = true },
            function(ev: EntityTransferDonePayload)
                if ev.result ~= "done" then
                    return
                end
                if ev.holder ~= nil and ev.seat == SEAT then
                    dock_thermostat.sync_appearance(ev.holder, thermostat, nil, true)
                end
                if ev.from_holder ~= nil and ev.from_seat == SEAT then
                    dock_thermostat.sync_appearance(ev.from_holder, thermostat, nil, false)
                end
            end
        )
    end
    if opts.parts == true and (opts.mode ~= "slot" or opts.on_parts_refresh ~= nil) then
        local on_refresh = opts.on_parts_refresh
        definition:handle("parts.refresh.done", { kind = "react", route = "parts" }, function(ev)
            if on_refresh ~= nil then
                on_refresh(ev)
            end
            if opts.mode ~= "slot" then
                ui.update_all({
                    owner = ev.subject,
                    view = build_view(ev.subject, opts, actions_view, nil),
                    actions = base_actions,
                })
            end
        end)
    end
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
