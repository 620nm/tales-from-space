-- Pack-owned dock thermostat loop, dial state, and part-scale evaluation.
-- Runs tg's `E = (target - T) * coeff * dt * C` (`chem_heater.dm:172`) on a
-- 0.5 s cadence over `sim.matter.add_energy` and `parts.scale`.
local dock_thermostat = {}

local ON_FIELD = "lunatic/tfs:dock_on"
local TARGET_FIELD = "lunatic/tfs:dock_target_k"
local SEAT = "dock"
local TCMB_K = 2.7
local CADENCE_SECS = 0.5
local MOLAR_EPSILON = 1e-12

export type ScaleLaw = {
    mul: number,
    add: number,
    lo: number?,
    hi: number?,
}

export type ThermostatOpts = {
    target_k: number,
    coeff: number,
    max_k: number,
    has_parts: boolean?,
    pipe_switch: boolean?,
    sprite_field: string?,
    loaded_sprite: string?,
    state_driven: boolean?,
    -- The machine's own pass calls `heat`; the switch starts no loop here.
    own_loop: boolean?,
    -- An element that cannot cool what stands above its setpoint.
    heat_only: boolean?,
    -- How far under its setpoint the matter may stand before `heat` acts.
    slack_k: number?,
    -- An element of this many watts at the stock `coeff`, which then scales the
    -- watts. A pass closes the whole gap as far as they reach.
    element_w: number?,
}

local tasks: { [string]: Task } = {}
local SCALE_KEYS = { "parts.scale" }
local ON_KEYS = { "on" }
local POWERED_KEYS = { "dock.powered" }

local function scale_knob(
    scales: { [string]: ScaleLaw }?,
    knob: string,
    base: number
): number
    if scales == nil then
        return base
    end
    local law = scales[knob]
    if law == nil then
        return base
    end
    local out = base * law.mul + law.add
    if law.lo ~= nil and out < law.lo then
        out = law.lo
    end
    if law.hi ~= nil and out > law.hi then
        out = law.hi
    end
    return out
end
dock_thermostat.scale_knob = scale_knob

local function read_scales(
    machine: Handle,
    has_parts: boolean?
): { [string]: ScaleLaw }?
    if not has_parts then
        return nil
    end
    local read = sim.property.read(machine, SCALE_KEYS)
    if read == nil then
        return nil
    end
    local row = read["parts.scale"] :: { value: { [string]: ScaleLaw }? }?
    return if row ~= nil then row.value else nil
end
dock_thermostat.read_scales = read_scales

local function is_on(machine: Handle, opts: ThermostatOpts): boolean
    if opts.pipe_switch then
        local read = sim.property.read(machine, ON_KEYS)
        if read == nil then
            return false
        end
        local row = read.on :: { value: boolean }?
        return row ~= nil and row.value == true
    end
    return sim.field.get(machine, ON_FIELD) == true
end
dock_thermostat.is_on = is_on

local function target_k(machine: Handle, opts: ThermostatOpts): number
    local stored = sim.field.get(machine, TARGET_FIELD)
    if type(stored) == "number" then
        return stored
    end
    return opts.target_k
end
dock_thermostat.target_k = target_k

local function is_powered(machine: Handle): boolean
    local read = sim.property.read(machine, POWERED_KEYS)
    if read == nil then
        return false
    end
    local row = read["dock.powered"] :: { value: boolean }?
    return row ~= nil and row.value == true
end
dock_thermostat.is_powered = is_powered

local function sync_appearance_with(
    machine: Handle,
    opts: ThermostatOpts,
    override_on: boolean?,
    override_loaded: boolean?,
    override_powered: boolean?
): ()
    if not machine.alive then
        return
    end
    local loaded = if override_loaded ~= nil
        then override_loaded
        else (#sim.seat.contents(machine, SEAT) > 0)
    if opts.sprite_field ~= nil and opts.loaded_sprite ~= nil then
        if loaded then
            sim.field.set({
                entity = machine,
                key = opts.sprite_field,
                value = opts.loaded_sprite,
            })
        else
            sim.field.clear({ entity = machine, key = opts.sprite_field })
        end
        return
    end
    if opts.state_driven then
        local on = if override_on ~= nil
            then override_on
            else is_on(machine, opts)
        local running = on and (if override_powered ~= nil then override_powered else is_powered(machine))
        local wanted = if running and loaded
            then "running_loaded"
            elseif running then "running"
            elseif loaded then "loaded"
            else "empty"
        if machine.state ~= wanted then
            sim.appearance.set_state({ entity = machine, state = wanted })
        end
    end
end

local function sync_appearance(
    machine: Handle,
    opts: ThermostatOpts,
    override_on: boolean?,
    override_loaded: boolean?
)
    sync_appearance_with(machine, opts, override_on, override_loaded, nil)
end
dock_thermostat.sync_appearance = sync_appearance

function dock_thermostat.dial_view(
    machine: Handle,
    opts: ThermostatOpts,
    override_target_k: number?
): { [string]: any }
    local scales = read_scales(machine, opts.has_parts)
    local scaled_max = scale_knob(scales, "max_k", opts.max_k)
    local max_k = if scaled_max > TCMB_K then scaled_max else TCMB_K
    local target = if override_target_k ~= nil
        then override_target_k
        else target_k(machine, opts)
    return {
        value = math.clamp(target, TCMB_K, max_k),
        min = TCMB_K,
        max = max_k,
        step = 10,
        decimals = 1,
    }
end

-- One `CADENCE_SECS` step of `machine`'s thermostat on the matter in `body`,
-- with no power check. Answers the joules it put in, negative for taken out.
local function heat(machine: Handle, body: Handle, opts: ThermostatOpts): number
    local read = sim.matter_read(body)
    if read == nil or read.moles <= MOLAR_EPSILON or read.heat_capacity_j_per_k <= 0 then
        return 0
    end
    local scales = read_scales(machine, opts.has_parts)
    local coeff = scale_knob(scales, "coeff", opts.coeff)
    local scaled_max = scale_knob(scales, "max_k", opts.max_k)
    local max_k = if scaled_max > TCMB_K then scaled_max else TCMB_K
    local raw_target = target_k(machine, opts)
    local target = if raw_target < TCMB_K
        then TCMB_K
        elseif raw_target > max_k then max_k
        else raw_target
    local slack_k = opts.slack_k
    if slack_k ~= nil and target - read.temp_k < slack_k and read.temp_k - target < slack_k then
        return 0
    end
    local gap_j = (target - read.temp_k) * read.heat_capacity_j_per_k
    local energy: number
    if opts.element_w ~= nil then
        local most_j = opts.element_w * coeff / opts.coeff * CADENCE_SECS
        energy = math.clamp(gap_j, -most_j, most_j)
    else
        energy = gap_j * math.clamp(coeff * CADENCE_SECS, 0, 1)
    end
    if energy > MOLAR_EPSILON or (energy < -MOLAR_EPSILON and opts.heat_only ~= true) then
        return if sim.matter.add_energy({ owner = body, joules = energy }) == nil then energy else 0
    end
    return 0
end
dock_thermostat.heat = heat

local function heat_step(machine: Handle, opts: ThermostatOpts)
    local powered = is_powered(machine)
    local vessel = sim.seat.contents(machine, SEAT)[1]
    if opts.state_driven then
        sync_appearance_with(machine, opts, true, vessel ~= nil, powered)
    end
    if powered and vessel ~= nil and vessel.alive then
        heat(machine, vessel, opts)
    end
end

local function stop_loop(machine: Handle)
    local key = tostring(machine)
    local existing = tasks[key]
    if existing ~= nil then
        existing:cancel()
        tasks[key] = nil
    end
end

local function next_pass_wait(): number
    local period = sim.ticks(CADENCE_SECS)
    if period <= 1 then
        return CADENCE_SECS
    end
    return sim.seconds(period - (sim.tick() % period))
end

local function start_loop(machine: Handle, opts: ThermostatOpts)
    stop_loop(machine)
    local key = tostring(machine)
    local task: Task
    task = sim.spawn_task(machine, function()
        while true do
            sim.sleep(next_pass_wait())
            if not machine.alive or not is_on(machine, opts) then
                break
            end
            heat_step(machine, opts)
        end
        if tasks[key] == task then
            tasks[key] = nil
        end
        if machine.alive and opts.state_driven then
            sync_appearance(machine, opts, false, nil)
        end
    end)
    tasks[key] = task
end

function dock_thermostat.toggle(
    machine: Handle,
    opts: ThermostatOpts,
    at: TileAddress?
): boolean
    local next_on = not is_on(machine, opts)
    if opts.pipe_switch then
        sim.property.set({ subject = machine, values = { on = next_on } })
    else
        sim.field.set({ entity = machine, key = ON_FIELD, value = next_on })
    end
    if not opts.own_loop then
        if next_on then
            start_loop(machine, opts)
        else
            stop_loop(machine)
        end
    end
    sync_appearance(machine, opts, next_on, nil)
    if at ~= nil then
        sim.sound.play({ sound = "click", at = at })
    end
    return next_on
end

function dock_thermostat.set_temperature(
    machine: Handle,
    opts: ThermostatOpts,
    raw: unknown,
    at: TileAddress?
): number?
    local typed = if type(raw) == "string" then tonumber(raw) else nil
    if typed == nil or typed ~= typed or typed == math.huge or typed == -math.huge then
        return nil
    end
    local scales = read_scales(machine, opts.has_parts)
    local scaled_max = scale_knob(scales, "max_k", opts.max_k)
    local max_k = if scaled_max > TCMB_K then scaled_max else TCMB_K
    local current = math.clamp(target_k(machine, opts), TCMB_K, max_k)
    local clamped = math.clamp(typed, TCMB_K, max_k)
    sim.field.set({ entity = machine, key = TARGET_FIELD, value = clamped })
    if clamped ~= current and at ~= nil then
        sim.sound.play({ sound = "click", at = at })
    end
    return clamped
end

return dock_thermostat
