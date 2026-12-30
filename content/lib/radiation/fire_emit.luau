-- Prompt gamma pulses from active tritium and supersaturated plasma fires:
-- tracks burning tiles from `matter.ignition.done` to `matter.extinguished.done`
-- on the engine's fixed 0.5 s atmos cadence (`STEP_DT_S = 0.5`) and fires
-- `sim.radiation.pulse` strictly proportional to moles burned per pass.
--
-- Conventional tritium combustion produces zero prompt gamma in reality; this is an
-- intentional SS13/tgstation hazard (`tgstation/code/modules/atmospherics/gasmixtures/reactions.dm:357`,
-- `code/__DEFINES/reactions.dm:71-81`; departure logged in `docs/RADIATION.md`).
local water_energy = require("@lib/matter/water_energy")

local fire_emit = {}

type ActiveBurnRow = {
    at: TileAddress,
    key: string,
    quiet: number,
}

fire_emit.POLL_TIMER = "lunatic/tfs:radiation_fire_poll"
fire_emit.POLL_SECONDS = 0.5
fire_emit.MAX_PULSES_PER_STEP = 16

-- Prompt gamma energy pulsed per mole of fuel reacted (J/mol, `docs/RADIATION.md`):
--   * `tritium_fire`: 1000 J/mol -> ~0.030 Sv at 2 m for a 0.5 mol burn and
--     ~0.30 Sv at 2 m (~1.21 Sv at 1 m) for a 5.0 mol burn.
--   * `plasma_fire_supersaturated`: 2000 J/mol -> ~0.023 Sv at 2 m for a 0.2 mol
--     supersaturated plasma burn before downstream tritium combustion.
fire_emit.TRITIUM_GAMMA_J_PER_MOL = 1000.0
fire_emit.SUPERSAT_GAMMA_J_PER_MOL = 2000.0

local TRITIUM_FIRE_RULE = "lunatic/reaction:tritium_fire"
local SUPERSAT_RULE = "lunatic/reaction:plasma_fire_supersaturated"

local TRACKED_RULES: { [string]: boolean } = table.freeze({
    [TRITIUM_FIRE_RULE] = true,
    [SUPERSAT_RULE] = true,
})

-- Reaction parameters mirrored from `content/reactions/tritium_fire.luau` and
-- `content/reactions/plasma_fire_supersaturated.luau`.
local BURN_FLOOR_K = 373.15
local MIN_REACTANT_MOL = 0.01
local RESIN_FLOOR = 0.1
local MIN_PULSE_MOL = 1e-9

local TRITIUM_CEILING_K = 847.0
local TRITIUM_DIVISOR = 2.0
local TRITIUM_O2_STOICH = 0.5
local TRITIUM_ENERGY_J_PER_MOL = water_energy.BURN_J_PER_MOL

local SUPERSAT_CEILING_K = 1643.15
local SUPERSAT_DIVISOR = 9.0
local SUPERSAT_O2_STOICH = 1.4
local SUPERSAT_O2_RATIO = 96.0
local SUPERSAT_ENERGY_J_PER_MOL = 3.0e6

local BISECT_STEPS = 10
local MAX_QUIET_POLLS = 4
local MAX_TILES_PER_STEP = 32
local MAX_TRACKED_FIRES = 256

local registered = false
local timer_armed = false
-- Active burning tiles by "x:y:z" bucket; each bucket holds rows distinguished
-- by `row.at == at` across map instances. Cleared on round boundaries.
local active_fires: { [string]: { ActiveBurnRow } } = {}
local active_count = 0
local poll_after_key: string? = nil

local function cell_key(at: TileAddress): string
    return at.x .. ":" .. at.y .. ":" .. at.z
end

local function gas_moles(reading: MatterRead, substance: string): number
    local held = reading.contents[substance]
    if held == nil or held.gas == nil then
        return 0.0
    end
    return held.gas
end

local function burn_ramp(temp_k: number, floor_k: number, ceiling_k: number): number
    if temp_k <= floor_k then
        return 0.0
    end
    if temp_k >= ceiling_k then
        return 1.0
    end
    return (temp_k - floor_k) / (ceiling_k - floor_k)
end

local function clamp_burn(proposed: number, fuel_mol: number, o2_mol: number, o2_stoich: number): number
    if proposed <= 0.0 then
        return 0.0
    end
    local cap = o2_mol / o2_stoich
    if fuel_mol < cap then
        cap = fuel_mol
    end
    if proposed < cap then
        return proposed
    end
    return cap
end

-- Recover the extent burned on the onset atmos step from post-step temperature
-- and remaining fuel by bisecting the monotone energy balance
-- `t_pre + extent(t_pre) * energy / C = t_after` on `[floor_k, temp_after_k]`.
local function estimate_onset_extent(
    fuel_after: number,
    temp_after_k: number,
    heat_cap_j_per_k: number,
    floor_k: number,
    ceiling_k: number,
    divisor: number,
    energy_j_per_mol: number
): number
    if fuel_after <= 0.0 or temp_after_k <= floor_k then
        return 0.0
    end
    if heat_cap_j_per_k <= 0.0 or energy_j_per_mol <= 0.0 then
        local frac = burn_ramp(temp_after_k, floor_k, ceiling_k) / divisor
        if frac <= 0.0 then
            return 0.0
        end
        return (frac / (1.0 - frac)) * fuel_after
    end
    local lo = floor_k
    local hi = temp_after_k
    for _ = 1, BISECT_STEPS do
        local mid = 0.5 * (lo + hi)
        local frac = burn_ramp(mid, floor_k, ceiling_k) / divisor
        local extent = (frac / (1.0 - frac)) * fuel_after
        local predicted_after = mid + (extent * energy_j_per_mol) / heat_cap_j_per_k
        if predicted_after < temp_after_k then
            lo = mid
        else
            hi = mid
        end
    end
    local t_pre = 0.5 * (lo + hi)
    local frac = burn_ramp(t_pre, floor_k, ceiling_k) / divisor
    if frac <= 0.0 then
        return 0.0
    end
    return (frac / (1.0 - frac)) * fuel_after
end

local function pulse_fire_gamma(at: TileAddress, burned_mol: number, j_per_mol: number, cause: string): boolean
    if burned_mol <= MIN_PULSE_MOL then
        return false
    end
    local gamma_j = burned_mol * j_per_mol
    if gamma_j <= 0.0 then
        return false
    end
    sim.radiation.pulse(at, { gamma = gamma_j }, { cause = cause })
    return true
end

local function emit_onset_step(at: TileAddress, reading: MatterRead, rule: string): ()
    local temp_k = reading.temp_k
    if temp_k <= BURN_FLOOR_K then
        return
    end
    local heat_cap = reading.heat_capacity_j_per_k
    if rule == TRITIUM_FIRE_RULE then
        local tritium_after = gas_moles(reading, "tritium")
        if tritium_after <= MIN_PULSE_MOL then
            return
        end
        local extent = estimate_onset_extent(
            tritium_after,
            temp_k,
            heat_cap,
            BURN_FLOOR_K,
            TRITIUM_CEILING_K,
            TRITIUM_DIVISOR,
            TRITIUM_ENERGY_J_PER_MOL
        )
        pulse_fire_gamma(at, extent, fire_emit.TRITIUM_GAMMA_J_PER_MOL, "tritium_fire")
    elseif rule == SUPERSAT_RULE then
        local plasma_after = gas_moles(reading, "plasma")
        if plasma_after <= MIN_PULSE_MOL then
            return
        end
        local extent = estimate_onset_extent(
            plasma_after,
            temp_k,
            heat_cap,
            BURN_FLOOR_K,
            SUPERSAT_CEILING_K,
            SUPERSAT_DIVISOR,
            SUPERSAT_ENERGY_J_PER_MOL
        )
        pulse_fire_gamma(at, extent, fire_emit.SUPERSAT_GAMMA_J_PER_MOL, "plasma_fire_supersaturated")
    end
end

-- Evaluate the upcoming 0.5 s atmos pass right before `step_matter_passes()`
-- runs on this tick, pulsing gamma strictly for whichever tracked rules qualify
-- within the remaining per-step pulse budget.
local function emit_upcoming_step(at: TileAddress, reading: MatterRead, pulse_budget: number): (boolean, number)
    if pulse_budget <= 0 then
        return false, 0
    end
    local temp_k = reading.temp_k
    if temp_k < BURN_FLOOR_K then
        return false, 0
    end
    if (reading.columns.atmos_resin or 0.0) >= RESIN_FLOOR then
        return false, 0
    end
    local o2 = gas_moles(reading, "o2")
    if o2 < MIN_REACTANT_MOL then
        return false, 0
    end

    local pulses_used = 0
    local plasma = gas_moles(reading, "plasma")
    if plasma >= MIN_REACTANT_MOL and o2 >= plasma * SUPERSAT_O2_RATIO then
        local ramp_p = burn_ramp(temp_k, BURN_FLOOR_K, SUPERSAT_CEILING_K)
        local extent_p = clamp_burn(ramp_p * plasma / SUPERSAT_DIVISOR, plasma, o2, SUPERSAT_O2_STOICH)
        if pulse_fire_gamma(at, extent_p, fire_emit.SUPERSAT_GAMMA_J_PER_MOL, "plasma_fire_supersaturated") then
            pulses_used += 1
        end
    end

    if pulses_used < pulse_budget then
        local tritium = gas_moles(reading, "tritium")
        if tritium >= MIN_REACTANT_MOL then
            local ramp_t = burn_ramp(temp_k, BURN_FLOOR_K, TRITIUM_CEILING_K)
            local extent_t = clamp_burn(ramp_t * tritium / TRITIUM_DIVISOR, tritium, o2, TRITIUM_O2_STOICH)
            if pulse_fire_gamma(at, extent_t, fire_emit.TRITIUM_GAMMA_J_PER_MOL, "tritium_fire") then
                pulses_used += 1
            end
        end
    end
    return pulses_used > 0, pulses_used
end

local function has_active_fires(): boolean
    return next(active_fires) ~= nil
end

local function arm_poll_timer(): ()
    if timer_armed then
        return
    end
    local refusal = sim.timer.schedule({
        id = fire_emit.POLL_TIMER,
        scope = "round",
        delay_seconds = fire_emit.POLL_SECONDS,
        payload = nil,
    })
    if refusal == nil then
        timer_armed = true
    end
end

local function find_row(key: string, at: TileAddress): ActiveBurnRow?
    local bucket = active_fires[key]
    if bucket == nil then
        return nil
    end
    for _, row in bucket do
        if row.at == at then
            return row
        end
    end
    return nil
end

local function remove_cell(at: TileAddress): ()
    local key = cell_key(at)
    local bucket = active_fires[key]
    if bucket == nil then
        return
    end
    local kept: { ActiveBurnRow } = {}
    local removed = 0
    for _, row in bucket do
        if row.at ~= at then
            kept[#kept + 1] = row
        else
            removed += 1
        end
    end
    if removed > 0 then
        active_count -= removed
        if active_count < 0 then
            active_count = 0
        end
    end
    if #kept == 0 then
        active_fires[key] = nil
    else
        active_fires[key] = kept
    end
    if timer_armed and not has_active_fires() then
        timer_armed = false
        poll_after_key = nil
        sim.timer.cancel({ scope = "round", id = fire_emit.POLL_TIMER })
    end
end

local function on_ignited(ev: MatterIgnitionDonePayload): ()
    if not TRACKED_RULES[ev.rule] then
        return
    end
    local at = ev.at
    local key = cell_key(at)
    local existing = find_row(key, at)
    if existing ~= nil then
        existing.quiet = 0
        arm_poll_timer()
        return
    end
    if active_count >= MAX_TRACKED_FIRES then
        return
    end
    local bucket = active_fires[key]
    if bucket == nil then
        bucket = {}
        active_fires[key] = bucket
    end
    bucket[#bucket + 1] = {
        at = at,
        key = key,
        quiet = 0,
    }
    active_count += 1
    local reading = sim.matter_read(at.matter)
    if reading ~= nil then
        emit_onset_step(at, reading, ev.rule)
    end
    arm_poll_timer()
end

local function on_extinguished(ev: MatterExtinguishedDonePayload): ()
    remove_cell(ev.at)
end

local function on_poll_timer(ev: TimerFirePayload): ()
    if ev.timer ~= fire_emit.POLL_TIMER then
        return
    end
    timer_armed = false
    if next(active_fires) == nil then
        poll_after_key = nil
        return
    end
    local keys: { string } = {}
    for key in active_fires do
        keys[#keys + 1] = key
    end
    local count = #keys
    table.sort(keys)

    local start_idx = 1
    local cursor = poll_after_key
    if cursor ~= nil then
        for i = 1, count do
            if keys[i] > cursor then
                start_idx = i
                break
            end
        end
    end

    local tiles_checked = 0
    local pulses_emitted = 0
    local stopped_early = false
    local last_key: string? = nil

    for offset = 0, count - 1 do
        if tiles_checked >= MAX_TILES_PER_STEP or pulses_emitted >= fire_emit.MAX_PULSES_PER_STEP then
            stopped_early = true
            break
        end
        local key = keys[((start_idx - 1 + offset) % count) + 1]
        local bucket = active_fires[key]
        if bucket == nil then
            continue
        end
        local kept: { ActiveBurnRow } = {}
        for idx_row = 1, #bucket do
            local row = bucket[idx_row]
            if tiles_checked >= MAX_TILES_PER_STEP or pulses_emitted >= fire_emit.MAX_PULSES_PER_STEP then
                kept[#kept + 1] = row
                stopped_early = true
                continue
            end
            tiles_checked += 1
            local at = row.at
            if not at.instance.alive then
                active_count -= 1
                continue
            end
            local reading = sim.matter_read(at.matter)
            if reading == nil then
                active_count -= 1
                continue
            end
            local pulsed, used =
                emit_upcoming_step(at, reading, fire_emit.MAX_PULSES_PER_STEP - pulses_emitted)
            pulses_emitted += used
            if pulsed then
                row.quiet = 0
                kept[#kept + 1] = row
            else
                row.quiet += 1
                if row.quiet < MAX_QUIET_POLLS then
                    kept[#kept + 1] = row
                else
                    active_count -= 1
                end
            end
        end
        if #kept == 0 then
            active_fires[key] = nil
        else
            active_fires[key] = kept
        end
        last_key = key
        if stopped_early then
            break
        end
    end

    if active_count < 0 then
        active_count = 0
    end
    poll_after_key = if stopped_early then last_key else nil
    if has_active_fires() then
        arm_poll_timer()
    end
end

-- Clear all tracked burning tiles on round boundaries.
function fire_emit.reset(): ()
    table.clear(active_fires)
    active_count = 0
    poll_after_key = nil
    timer_armed = false
end

-- Subscribe to ignition/extinguish edges, the 0.5 s round poll timer, and round
-- lifecycle resets. Safe to call more than once.
function fire_emit.register(): ()
    if registered then
        return
    end
    registered = true

    local poll_timer = sim.define("timer", fire_emit.POLL_TIMER, { scope = "round" })
    poll_timer:handle("timer.fire", { kind = "react" }, on_poll_timer)

    sim.handle("matter.ignition.done", { kind = "react" }, on_ignited)
    sim.handle("matter.extinguished.done", { kind = "react" }, on_extinguished)
    sim.handle("round.bootstrap", { kind = "react" }, fire_emit.reset)
    sim.handle("round.end", { kind = "react" }, fire_emit.reset)
end

return fire_emit
