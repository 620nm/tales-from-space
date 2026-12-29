-- Nonlinear UF6 neutron reflection heating loop, thermal-siphon direction
-- control, and examine status for the Layer-3 reflection chamber
-- (structures/process/reflection_chamber.luau). What the chamber wears is
-- lib/process/reflection_chamber_look.luau.
local phase_flush_policy = require("@lib/matter/phase_flush_policy")
local pipe_sides = require("@lib/process/pipe_sides")
local chamber_look = require("@lib/process/reflection_chamber_look")
local research_awards = require("@lib/research/awards")

local reflection_chamber = {}

type BoolRow = { value: boolean }
type NumberRow = {
    value: number,
    min: number?,
    max: number?,
}

local FLUSH_REFUSE_STATES: { [string]: string } = {
    broken = "lunatic/tfs:structures.reflection_chamber.broken_flush_refusal",
    destroyed = "lunatic/tfs:structures.reflection_chamber.broken_flush_refusal",
}
table.freeze(FLUSH_REFUSE_STATES)

local FLUSH_POLICY: phase_flush_policy.ContainerPolicy = {
    refuse_states = FLUSH_REFUSE_STATES,
}
table.freeze(FLUSH_POLICY)
reflection_chamber.FLUSH_POLICY = FLUSH_POLICY

-- 5 Hz pass interval keeps every call well under the engine's 1 MJ per-tick
-- `sim.matter.add_energy` ceiling (`SCRIPT_ENERGY_CEILING_J`) up to 5 MW.
local PASS_SECONDS = 0.2
local MIN_UF6_MOL = 0.01
local LINEAR_W_PER_MOL = 600.0
local QUAD_W_PER_MOL2 = 100.0
local CRITICAL_K = 600.0
local OVERHEATED_K = 1100.0
local SUPERCRITICAL_K = 1800.0
local WATCH_VAR = "lunatic/tfs:reflection_watching"
-- The chamber's switch position. The prototype's `engaged` placement flag
-- writes this same var, so a map can place a chamber already running
-- without making a thermal band a placed variant.
local ENABLED_VAR = "lunatic/tfs:reflection_enabled"
-- The states whose picture is whole: no layers and no light.
local BARE_STATES: { [string]: boolean } = {
    open = true,
    broken = true,
    destroyed = true,
}
local OPERATIONAL_STATES: { [string]: boolean } = {
    subcritical = true,
    critical = true,
    overheated = true,
    supercritical = true,
}

reflection_chamber.PASS_SECONDS = PASS_SECONDS
reflection_chamber.MIN_UF6_MOL = MIN_UF6_MOL
reflection_chamber.LINEAR_W_PER_MOL = LINEAR_W_PER_MOL
reflection_chamber.QUAD_W_PER_MOL2 = QUAD_W_PER_MOL2
reflection_chamber.CRITICAL_K = CRITICAL_K
reflection_chamber.OVERHEATED_K = OVERHEATED_K
reflection_chamber.SUPERCRITICAL_K = SUPERCRITICAL_K
reflection_chamber.WATCH_VAR = WATCH_VAR
reflection_chamber.ENABLED_VAR = ENABLED_VAR

local STATUS_BY_STATE: { [string]: string } = {
    standby = "lunatic/tfs:lib.reflection_chamber.status_standby",
    subcritical = "lunatic/tfs:lib.reflection_chamber.status_subcritical",
    critical = "lunatic/tfs:lib.reflection_chamber.status_critical",
    overheated = "lunatic/tfs:lib.reflection_chamber.status_overheated",
    supercritical = "lunatic/tfs:lib.reflection_chamber.status_supercritical",
    open = "lunatic/tfs:lib.reflection_chamber.status_open",
    broken = "lunatic/tfs:lib.reflection_chamber.status_broken",
    destroyed = "lunatic/tfs:lib.reflection_chamber.status_destroyed",
}

local MESSAGE_KEYS: { string } = {
    "lunatic/tfs:lib.reflection_chamber.status_on",
    "lunatic/tfs:lib.reflection_chamber.status_off",
    "lunatic/tfs:lib.reflection_chamber.enabled",
    "lunatic/tfs:lib.reflection_chamber.disabled",
    "lunatic/tfs:lib.reflection_chamber.flow_west_to_east",
    "lunatic/tfs:lib.reflection_chamber.flow_east_to_west",
    "lunatic/tfs:lib.reflection_chamber.flow_north_to_south",
    "lunatic/tfs:lib.reflection_chamber.flow_south_to_north",
    "lunatic/tfs:lib.reflection_chamber.flow_set_west_to_east",
    "lunatic/tfs:lib.reflection_chamber.flow_set_east_to_west",
    "lunatic/tfs:lib.reflection_chamber.flow_set_north_to_south",
    "lunatic/tfs:lib.reflection_chamber.flow_set_south_to_north",
    "lunatic/tfs:lib.reflection_chamber.status_standby",
    "lunatic/tfs:lib.reflection_chamber.status_subcritical",
    "lunatic/tfs:lib.reflection_chamber.status_critical",
    "lunatic/tfs:lib.reflection_chamber.status_overheated",
    "lunatic/tfs:lib.reflection_chamber.status_supercritical",
    "lunatic/tfs:lib.reflection_chamber.status_open",
    "lunatic/tfs:lib.reflection_chamber.status_broken",
    "lunatic/tfs:lib.reflection_chamber.status_destroyed",
}

function reflection_chamber.message_keys(): { string }
    return MESSAGE_KEYS
end

local function clamp_dial(row: NumberRow, raw: unknown): number?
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

local function uf6_moles(reading: MatterRead): number
    local u = reading.contents["uf6"]
    if u == nil then
        return 0
    end
    return (u.gas or 0) + (u.liquid or 0) + (u.solid or 0)
end

function reflection_chamber.enabled(chamber: Handle): boolean
    return sim.field.get(chamber, ENABLED_VAR) == true
end

function reflection_chamber.is_intact(chamber: Handle): boolean
    local state = chamber.state
    return state ~= "broken" and state ~= "destroyed"
end

function reflection_chamber.reversed(chamber: Handle): boolean
    local props = sim.property.read(chamber, { "inverted" })
    if props == nil then
        return false
    end
    local row = props.inverted :: BoolRow?
    return row ~= nil and row.value == true
end

local function state_for_temperature(temp_k: number): string
    if temp_k >= SUPERCRITICAL_K then
        return "supercritical"
    elseif temp_k >= OVERHEATED_K then
        return "overheated"
    elseif temp_k >= CRITICAL_K then
        return "critical"
    end
    return "subcritical"
end

-- Tank-window actions: engage/disengage the reflector train or reverse the
-- thermal siphon direction.
function reflection_chamber.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local action = ev.action
    local chamber = ev.subject
    if action == "toggle_power" then
        if not reflection_chamber.is_intact(chamber) then
            return true
        end
        local engaged = not reflection_chamber.enabled(chamber)
        sim.field.set({ entity = chamber, key = ENABLED_VAR, value = engaged })
        if engaged then
            if chamber.state == "standby" then
                local reading = sim.matter_read(chamber)
                if reading ~= nil and uf6_moles(reading) >= MIN_UF6_MOL then
                    sim.appearance.set_state({ entity = chamber, state = state_for_temperature(reading.temp_k) })
                end
            end
        elseif OPERATIONAL_STATES[chamber.state or ""] then
            sim.appearance.set_state({ entity = chamber, state = "standby" })
        end
        local key = if engaged
            then "lunatic/tfs:lib.reflection_chamber.enabled"
            else "lunatic/tfs:lib.reflection_chamber.disabled"
        sim.message.send({ recipient = ev.actor, message = sim.msg(key, {}) })
        return true
    elseif action == "reverse_flow" then
        if not reflection_chamber.is_intact(chamber) then
            return true
        end
        local next_reversed = not reflection_chamber.reversed(chamber)
        if sim.property.set({ subject = chamber, values = { inverted = next_reversed } }) == nil then
            local key = "lunatic/tfs:lib.reflection_chamber.flow_set_" .. pipe_sides.flow(chamber, next_reversed)
            sim.message.send({ recipient = ev.actor, message = sim.msg(key, {}) })
        end
        return true
    elseif action == "stop_kpa" or action == "target_kpa" then
        if not reflection_chamber.is_intact(chamber) then
            return true
        end
        local props = sim.property.read(chamber, { action })
        local row = if props ~= nil then (props[action] :: NumberRow?) else nil
        if row == nil then
            return true
        end
        local clamped = clamp_dial(row, ev.value)
        if clamped == nil then
            return true
        end
        if
            sim.property.set({ subject = chamber, values = { [action] = clamped } }) == nil
            and clamped ~= row.value
        then
            sim.sound.play({ sound = "click", at = ev.at })
        end
        return true
    end
    return { replaced = false }
end

-- What a task's chamber wears; nil until dressed and while its panel is off.
type Dressed = { look: chamber_look.ChamberLook? }

local function step_chamber(chamber: Handle, add_heat: boolean, dressed: Dressed): boolean
    if not chamber.alive then
        return false
    end
    local state = chamber.state
    if state == "broken" or state == "destroyed" then
        sim.field.set({ entity = chamber, key = WATCH_VAR, value = false })
        return false
    end
    if state == "open" then
        dressed.look = nil
        return true
    end
    local reading = sim.matter_read(chamber)
    local next_state = "standby"
    local watts = 0
    if reading ~= nil and reflection_chamber.enabled(chamber) then
        local n_uf6 = uf6_moles(reading)
        if n_uf6 >= MIN_UF6_MOL then
            watts = QUAD_W_PER_MOL2 * n_uf6 * n_uf6 + LINEAR_W_PER_MOL * n_uf6
            if add_heat then
                local joules = watts * PASS_SECONDS
                if sim.matter.add_energy({ owner = chamber, joules = joules }) == nil then
                    research_awards.record_progress("sci_reflection_heat", joules, {
                        site = chamber.tile,
                        target_key = tostring(chamber),
                    })
                end
            end
            next_state = state_for_temperature(reading.temp_k)
        end
    end
    if chamber.state ~= next_state then
        sim.appearance.set_state({ entity = chamber, state = next_state })
    end
    local look = chamber_look.of({
        state = next_state,
        watts = watts,
        pressure_kpa = if reading ~= nil then reading.pressure_kpa else 0,
    }, dressed.look)
    chamber_look.wear(chamber, look)
    dressed.look = look
    return true
end

function reflection_chamber.ensure_watch(chamber: Handle): ()
    if
        not chamber.alive
        or chamber.prototype ~= "reflection_chamber"
        or sim.field.get(chamber, WATCH_VAR) == true
    then
        return
    end
    sim.field.set({ entity = chamber, key = WATCH_VAR, value = true })
    sim.spawn_task(chamber, function()
        local dressed: Dressed = {}
        sim.sleep(sim.seconds(1))
        if not step_chamber(chamber, false, dressed) then
            return
        end
        local pass_ticks = math.max(1, sim.ticks(PASS_SECONDS))
        while chamber.alive do
            sim.sleep(sim.seconds(pass_ticks))
            if not step_chamber(chamber, true, dressed) then
                return
            end
        end
    end)
end

function reflection_chamber.on_initialize(ev: EntityInitializeDonePayload): ()
    reflection_chamber.ensure_watch(ev.entity)
end

-- A chamber opened, broken or destroyed loses its layers and light with the
-- picture; the loop dresses a shut one on its next pass.
function reflection_chamber.on_changed(ev: StructureChangedPayload): ()
    local chamber = ev.structure
    if chamber.alive and BARE_STATES[ev.state or ""] then
        chamber_look.strip(chamber)
    end
    reflection_chamber.ensure_watch(chamber)
end

function reflection_chamber.examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local subject = ev.subject
    if subject == nil then
        return { lines = lines }
    end
    local state = subject.state or "standby"
    local key = STATUS_BY_STATE[state]
    if key ~= nil then
        lines[#lines + 1] = { key = key, message = sim.msg(key, {}) }
    end
    if reflection_chamber.is_intact(subject) then
        if state ~= "open" then
            local switch = if reflection_chamber.enabled(subject)
                then "lunatic/tfs:lib.reflection_chamber.status_on"
                else "lunatic/tfs:lib.reflection_chamber.status_off"
            lines[#lines + 1] = { key = switch, message = sim.msg(switch, {}) }
        end
        local flow = "lunatic/tfs:lib.reflection_chamber.flow_"
            .. pipe_sides.flow(subject, reflection_chamber.reversed(subject))
        lines[#lines + 1] = { key = flow, message = sim.msg(flow, {}) }
    end
    return { lines = lines }
end

return reflection_chamber
