-- Pure policy, declarative actions, and per-cycle draw math for the four
-- engineering plumbing phase-scrubbing power tools and opt-in container targets.
-- Prototype-sandbox safe: holds no `sim` calls.
local action_rules = require("@lib/action_rules")
local ui_label = require("@lib/ui_label")

local phase_flush_policy = {}

export type FlushMode = "pig" | "bilge" | "bleed" | "vacuum"
export type PhaseName = "solid" | "liquid" | "gas" | "suspended"

export type ToolProfile = {
    id: string,
    cycle_seconds: number,
    fixed_mode: FlushMode?,
}

export type ContainerPolicy = {
    read refuse_states: { [string]: string }?,
    read allowed_modes: { [FlushMode]: boolean }?,
    read mode_refusal_key: string?,
    read require_unsealed: boolean?,
    read rate_scale: number?,
}

export type PlannedDraw = {
    phases: { PhaseName },
    amount: number | "all",
    reason: string,
    empties: boolean,
}

export type ModeSpec = {
    mode: FlushMode,
    index: number,
    single_tool: string?,
    affordance: string,
    sound: string,
    start_pipe_key: string,
    start_container_key: string,
    done_pipe_key: string,
    done_container_key: string,
    empty_pipe_key: string,
    empty_container_key: string,
    selected_key: string,
}

phase_flush_policy.TOOL_TAG = "phase_flush"
phase_flush_policy.LANCE_ID = "phase_lance"

-- Below one millimole a phase is empty for flushing (matches lib/vessel.luau).
phase_flush_policy.DREGS_MOL = 0.001

-- One pipe tile holds 70 L (content/tuning.luau: length_volume_m3 = 0.070).
-- Condensed draws are volume-calibrated so dense solids/liquids clear at a
-- predictable pace regardless of molar density; gas draws use a swept volume
-- with a molar floor so high-pressure mains bleed briskly and low-pressure
-- tails still finish in finite cycles.
phase_flush_policy.SOLID_ML_PER_CYCLE = 200_000
phase_flush_policy.LIQUID_ML_PER_CYCLE = 250_000
phase_flush_policy.GAS_SWEEP_L_PER_CYCLE = 500
phase_flush_policy.GAS_MIN_MOL_PER_CYCLE = 50

-- Hard upper bound on repeating cycles per invocation (luau-standards rule 2):
-- 200 cycles clears up to 40,000 L of solid ice or 50,000 L of liquid.
phase_flush_policy.MAX_CYCLES = 200

-- Minimum free landing volume on the discharge tile before attempting to vent
-- suspended particulates (pure gas, liquid, and solid room discharges are
-- unbounded, while suspended settling requires positive landing headspace).
local MIN_SUSPENDED_HEADSPACE_L = 0.001
local DEFAULT_MODE_REFUSAL_KEY = "lunatic/tfs:ui.refusal.phase_flush_mode"

local SOLID_PHASES: { PhaseName } = { "solid" }
table.freeze(SOLID_PHASES)
local LIQUID_PHASES: { PhaseName } = { "liquid" }
table.freeze(LIQUID_PHASES)
local GAS_PHASES: { PhaseName } = { "gas" }
table.freeze(GAS_PHASES)
local SUSPENDED_PHASES: { PhaseName } = { "suspended" }
table.freeze(SUSPENDED_PHASES)

phase_flush_policy.LANCE_MODES = table.freeze({
    "pig",
    "bilge",
    "bleed",
    "vacuum",
}) :: { FlushMode }

phase_flush_policy.TOOLS = table.freeze({
    solid_scrubber = table.freeze({
        id = "solid_scrubber",
        cycle_seconds = 1.5,
        fixed_mode = "pig",
    }),
    bilge_siphon = table.freeze({
        id = "bilge_siphon",
        cycle_seconds = 1.5,
        fixed_mode = "bilge",
    }),
    gas_bleeder = table.freeze({
        id = "gas_bleeder",
        cycle_seconds = 1.5,
        fixed_mode = "bleed",
    }),
    phase_lance = table.freeze({
        id = "phase_lance",
        cycle_seconds = 1.0,
        fixed_mode = nil,
    }),
}) :: { [string]: ToolProfile }

phase_flush_policy.MODES = table.freeze({
    pig = table.freeze({
        mode = "pig",
        index = 0,
        single_tool = "solid_scrubber",
        affordance = "lunatic/tfs:ui.affordance.flush_solid",
        sound = "ratchet",
        start_pipe_key = "lunatic/tfs:lib.phase_flush.start_pig_pipe",
        start_container_key = "lunatic/tfs:lib.phase_flush.start_pig_container",
        done_pipe_key = "lunatic/tfs:lib.phase_flush.done_pig_pipe",
        done_container_key = "lunatic/tfs:lib.phase_flush.done_pig_container",
        empty_pipe_key = "lunatic/tfs:lib.phase_flush.empty_pig_pipe",
        empty_container_key = "lunatic/tfs:lib.phase_flush.empty_pig_container",
        selected_key = "lunatic/tfs:lib.phase_flush.lance_mode_pig",
    }),
    bilge = table.freeze({
        mode = "bilge",
        index = 1,
        single_tool = "bilge_siphon",
        affordance = "lunatic/tfs:ui.affordance.flush_liquid",
        sound = "slosh",
        start_pipe_key = "lunatic/tfs:lib.phase_flush.start_bilge_pipe",
        start_container_key = "lunatic/tfs:lib.phase_flush.start_bilge_container",
        done_pipe_key = "lunatic/tfs:lib.phase_flush.done_bilge_pipe",
        done_container_key = "lunatic/tfs:lib.phase_flush.done_bilge_container",
        empty_pipe_key = "lunatic/tfs:lib.phase_flush.empty_bilge_pipe",
        empty_container_key = "lunatic/tfs:lib.phase_flush.empty_bilge_container",
        selected_key = "lunatic/tfs:lib.phase_flush.lance_mode_bilge",
    }),
    bleed = table.freeze({
        mode = "bleed",
        index = 2,
        single_tool = "gas_bleeder",
        affordance = "lunatic/tfs:ui.affordance.flush_gas",
        sound = "hiss",
        start_pipe_key = "lunatic/tfs:lib.phase_flush.start_bleed_pipe",
        start_container_key = "lunatic/tfs:lib.phase_flush.start_bleed_container",
        done_pipe_key = "lunatic/tfs:lib.phase_flush.done_bleed_pipe",
        done_container_key = "lunatic/tfs:lib.phase_flush.done_bleed_container",
        empty_pipe_key = "lunatic/tfs:lib.phase_flush.empty_bleed_pipe",
        empty_container_key = "lunatic/tfs:lib.phase_flush.empty_bleed_container",
        selected_key = "lunatic/tfs:lib.phase_flush.lance_mode_bleed",
    }),
    vacuum = table.freeze({
        mode = "vacuum",
        index = 3,
        single_tool = nil,
        affordance = "lunatic/tfs:ui.affordance.flush_vacuum",
        sound = "hiss",
        start_pipe_key = "lunatic/tfs:lib.phase_flush.start_vacuum_pipe",
        start_container_key = "lunatic/tfs:lib.phase_flush.start_vacuum_container",
        done_pipe_key = "lunatic/tfs:lib.phase_flush.done_vacuum_pipe",
        done_container_key = "lunatic/tfs:lib.phase_flush.done_vacuum_container",
        empty_pipe_key = "lunatic/tfs:lib.phase_flush.empty_vacuum_pipe",
        empty_container_key = "lunatic/tfs:lib.phase_flush.empty_vacuum_container",
        selected_key = "lunatic/tfs:lib.phase_flush.lance_mode_vacuum",
    }),
}) :: { [FlushMode]: ModeSpec }

local function mode_selector(spec: ModeSpec): action_rules.Selector
    local lance_match: action_rules.Selector = {
        all = {
            action_rules.fact("held.proto", phase_flush_policy.LANCE_ID),
            action_rules.fact("held.mode", spec.index),
        },
    }
    if spec.single_tool ~= nil then
        return {
            any = {
                action_rules.fact("held.proto", spec.single_tool),
                lance_match,
            },
        }
    end
    return lance_match
end

local function build_refusals(refuse_states: { [string]: string }?): { action_rules.Refusal }?
    if refuse_states == nil then
        return nil
    end
    local keys: { string } = {}
    for state_name in refuse_states do
        keys[#keys + 1] = state_name
    end
    if #keys == 0 then
        return nil
    end
    table.sort(keys)
    local out: { action_rules.Refusal } = {}
    for _, state_name in keys do
        out[#out + 1] = {
            when = action_rules.fact("target.state", state_name),
            label = ui_label.pack(refuse_states[state_name]),
        }
    end
    return out
end

local function sum_phases(sample: MatterRead): (number, number, number, number, number, number)
    local solid_mol = 0
    local solid_ml = 0
    local liquid_mol = 0
    local liquid_ml = 0
    local gas_mol = 0
    local suspended_mol = 0
    for _, entry in sample.contents do
        if entry.solid ~= nil and entry.solid > 0 then
            solid_mol += entry.solid
        end
        if entry.solid_ml ~= nil and entry.solid_ml > 0 then
            solid_ml += entry.solid_ml
        end
        if entry.liquid ~= nil and entry.liquid > 0 then
            liquid_mol += entry.liquid
        end
        if entry.liquid_ml ~= nil and entry.liquid_ml > 0 then
            liquid_ml += entry.liquid_ml
        end
        if entry.gas ~= nil and entry.gas > 0 then
            gas_mol += entry.gas
        end
        if entry.suspended ~= nil and entry.suspended > 0 then
            suspended_mol += entry.suspended
        end
    end
    return solid_mol, solid_ml, liquid_mol, liquid_ml, gas_mol, suspended_mol
end

local function plan_condensed_draw(
    moles: number,
    volume_ml: number,
    budget_ml: number,
    phases: { PhaseName },
    reason: string
): PlannedDraw?
    if moles <= phase_flush_policy.DREGS_MOL then
        return nil
    end
    if volume_ml <= budget_ml or volume_ml <= 0 then
        return {
            phases = phases,
            amount = "all",
            reason = reason,
            empties = true,
        }
    end
    local draw_mol = moles * (budget_ml / volume_ml)
    if draw_mol >= moles - phase_flush_policy.DREGS_MOL then
        return {
            phases = phases,
            amount = "all",
            reason = reason,
            empties = true,
        }
    end
    return {
        phases = phases,
        amount = draw_mol,
        reason = reason,
        empties = false,
    }
end

local function plan_dispersed_draw(
    moles: number,
    headspace_l: number,
    scale: number,
    phases: { PhaseName },
    reason: string
): PlannedDraw?
    if moles <= phase_flush_policy.DREGS_MOL then
        return nil
    end
    local effective_headspace = if headspace_l > 1.0 then headspace_l else 1.0
    local sweep_share = (phase_flush_policy.GAS_SWEEP_L_PER_CYCLE * scale) / effective_headspace
    if sweep_share > 1.0 then
        sweep_share = 1.0
    end
    local swept_mol = moles * sweep_share
    local min_mol = phase_flush_policy.GAS_MIN_MOL_PER_CYCLE * scale
    local draw_mol = if swept_mol > min_mol then swept_mol else min_mol
    if draw_mol >= moles - phase_flush_policy.DREGS_MOL then
        return {
            phases = phases,
            amount = "all",
            reason = reason,
            empties = true,
        }
    end
    return {
        phases = phases,
        amount = draw_mol,
        reason = reason,
        empties = false,
    }
end

-- Declarative primary action for a single-mode tool targeting exposed pipe runs.
function phase_flush_policy.pipe_action(mode: FlushMode): action_rules.Action
    local spec = phase_flush_policy.MODES[mode]
    return {
        id = "flush_pipe",
        gesture = "primary",
        route = "held",
        label = spec.affordance,
        target = action_rules.conduit("pipe"),
    }
end

-- Declarative actions for the Chief Engineer's 4-mode phase lance:
-- mode-gated pipe flushing plus self and secondary mode-cycle controls.
function phase_flush_policy.lance_actions(): { action_rules.Action }
    local rows: { action_rules.Action } = {}
    local pipe_target = action_rules.conduit("pipe")
    for _, mode in phase_flush_policy.LANCE_MODES do
        local spec = phase_flush_policy.MODES[mode]
        rows[#rows + 1] = {
            id = "flush_pipe",
            gesture = "primary",
            route = "held",
            label = spec.affordance,
            target = pipe_target,
            visible = action_rules.fact("held.mode", spec.index),
        }
    end
    local cycle_label = "lunatic/tfs:ui.affordance.cycle_phase_mode"
    rows[#rows + 1] = action_rules.gesture_use("cycle_mode", "self", cycle_label)
    rows[#rows + 1] = action_rules.gesture_use("secondary_cycle_mode", "secondary", cycle_label)
    return rows
end

-- Convenience constructor for a container policy that refuses flushing while
-- the container is in the `broken` state.
function phase_flush_policy.refuse_broken(refusal_key: string): ContainerPolicy
    local states: { [string]: string } = { broken = refusal_key }
    table.freeze(states)
    local out: ContainerPolicy = { refuse_states = states }
    table.freeze(out)
    return out
end

-- Declarative receiver rows for an opted-in matter container. Shares one `id`
-- across mode rows gated by `visible` so non-phase hands see no row and fall
-- through to panels, tools, or pickup untouched. Disallowed modes still declare
-- a refusal row so hover tooltips and clicks state why the mode is rejected.
function phase_flush_policy.container_actions(policy: ContainerPolicy?): { action_rules.Action }
    local allowed = if policy ~= nil then policy.allowed_modes else nil
    local refusals = build_refusals(if policy ~= nil then policy.refuse_states else nil)
    local mode_refusal_key = if policy ~= nil and policy.mode_refusal_key ~= nil
        then policy.mode_refusal_key
        else DEFAULT_MODE_REFUSAL_KEY
    local mode_refusal: { action_rules.Refusal } = {
        { when = true, label = ui_label.pack(mode_refusal_key) },
    }
    local held_tag = action_rules.fact("held.tag", phase_flush_policy.TOOL_TAG)
    local rows: { action_rules.Action } = {}
    for _, mode in phase_flush_policy.LANCE_MODES do
        local spec = phase_flush_policy.MODES[mode]
        local row_refusals = if allowed == nil or allowed[mode] == true
            then refusals
            else mode_refusal
        rows[#rows + 1] = {
            id = "phase_flush",
            gesture = "primary",
            route = "receiver",
            label = spec.affordance,
            target = true,
            held = held_tag,
            visible = mode_selector(spec),
            uses_held = true,
            refuse = row_refusals,
        }
    end
    return rows
end

-- Concatenates action row lists without mutating callers' tables.
function phase_flush_policy.append_actions(
    base: { action_rules.Action },
    extra: { action_rules.Action }
): { action_rules.Action }
    local out: { action_rules.Action } = {}
    for _, row in base do
        out[#out + 1] = row
    end
    for _, row in extra do
        out[#out + 1] = row
    end
    return out
end

function phase_flush_policy.has_matching_matter(sample: MatterRead, mode: FlushMode): boolean
    local solid_mol, _, liquid_mol, _, gas_mol, suspended_mol = sum_phases(sample)
    local dispersed_mol = gas_mol + suspended_mol
    if mode == "pig" then
        return solid_mol > phase_flush_policy.DREGS_MOL
    elseif mode == "bilge" then
        return liquid_mol > phase_flush_policy.DREGS_MOL
    elseif mode == "bleed" then
        return dispersed_mol > phase_flush_policy.DREGS_MOL
    end
    return solid_mol > phase_flush_policy.DREGS_MOL
        or liquid_mol > phase_flush_policy.DREGS_MOL
        or dispersed_mol > phase_flush_policy.DREGS_MOL
end

-- Plans per-cycle phase draws from `sample`. Returns `(draws, suspended_blocked)`
-- where `suspended_blocked` is true if suspended particulates remain in the
-- source but `dest_headspace_l` cannot accept them (e.g. a flooded tile). Pure
-- gas draws stay decoupled from suspended draws so flooding never blocks gas.
function phase_flush_policy.plan_cycle_draws(
    sample: MatterRead,
    mode: FlushMode,
    rate_scale: number?,
    dest_headspace_l: number?
): ({ PlannedDraw }, boolean)
    local scale = if rate_scale ~= nil and rate_scale > 0 and rate_scale < math.huge
        then rate_scale
        else 1.0
    local solid_mol, solid_ml, liquid_mol, liquid_ml, gas_mol, suspended_mol = sum_phases(sample)
    local draws: { PlannedDraw } = {}
    local suspended_blocked = false
    if mode == "pig" or mode == "vacuum" then
        local draw = plan_condensed_draw(
            solid_mol,
            solid_ml,
            phase_flush_policy.SOLID_ML_PER_CYCLE * scale,
            SOLID_PHASES,
            "phase_flush_solid"
        )
        if draw ~= nil then
            draws[#draws + 1] = draw
        end
    end
    if mode == "bilge" or mode == "vacuum" then
        local draw = plan_condensed_draw(
            liquid_mol,
            liquid_ml,
            phase_flush_policy.LIQUID_ML_PER_CYCLE * scale,
            LIQUID_PHASES,
            "phase_flush_liquid"
        )
        if draw ~= nil then
            draws[#draws + 1] = draw
        end
    end
    if mode == "bleed" or mode == "vacuum" then
        local gas_draw = plan_dispersed_draw(
            gas_mol,
            sample.headspace_l,
            scale,
            GAS_PHASES,
            "phase_flush_gas"
        )
        if gas_draw ~= nil then
            draws[#draws + 1] = gas_draw
        end
        if suspended_mol > phase_flush_policy.DREGS_MOL then
            if dest_headspace_l ~= nil and dest_headspace_l <= MIN_SUSPENDED_HEADSPACE_L then
                suspended_blocked = true
            else
                local susp_draw = plan_dispersed_draw(
                    suspended_mol,
                    sample.headspace_l,
                    scale,
                    SUSPENDED_PHASES,
                    "phase_flush_suspended"
                )
                if susp_draw ~= nil then
                    draws[#draws + 1] = susp_draw
                end
            end
        end
    end
    return draws, suspended_blocked
end

return phase_flush_policy
