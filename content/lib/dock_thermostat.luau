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
}

local tasks: { [string]: Task } = {}

function dock_thermostat.scale_knob(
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

function dock_thermostat.read_scales(
    machine: Handle,
    has_parts: boolean?
): { [string]: ScaleLaw }?
    if not has_parts then
        return nil
    end
    local read = sim.property.read(machine, { "parts.scale" })
    if read == nil then
        return nil
    end
    local row = read["parts.scale"] :: { value: { [string]: ScaleLaw }? }?
    return if row ~= nil then row.value else nil
end

function dock_thermostat.is_on(machine: Handle, opts: ThermostatOpts): boolean
    if opts.pipe_switch then
        local read = sim.property.read(machine, { "on" })
        if read == nil then
            return false
        end
        local row = read.on :: { value: boolean }?
        return row ~= nil and row.value == true
    end
    return sim.field.get(machine, ON_FIELD) == true
end

function dock_thermostat.target_k(machine: Handle, opts: ThermostatOpts): number
    local stored = sim.field.get(machine, TARGET_FIELD)
    if type(stored) == "number" then
        return stored
    end
    return opts.target_k
end

function dock_thermostat.is_powered(machine: Handle): boolean
    local read = sim.property.read(machine, { "dock.powered" })
    if read == nil then
        return false
    end
    local row = read["dock.powered"] :: { value: boolean }?
    return row ~= nil and row.value == true
end

function dock_thermostat.sync_appearance(
    machine: Handle,
    opts: ThermostatOpts,
    override_on: boolean?,
    override_loaded: boolean?
)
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
            else dock_thermostat.is_on(machine, opts)
        local running = on and dock_thermostat.is_powered(machine)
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

function dock_thermostat.dial_view(
    machine: Handle,
    opts: ThermostatOpts,
    override_target_k: number?
): { [string]: any }
    local scales = dock_thermostat.read_scales(machine, opts.has_parts)
    local max_k = math.max(TCMB_K, dock_thermostat.scale_knob(scales, "max_k", opts.max_k))
    local target = if override_target_k ~= nil
        then override_target_k
        else dock_thermostat.target_k(machine, opts)
    return {
        value = math.clamp(target, TCMB_K, max_k),
        min = TCMB_K,
        max = max_k,
        step = 10,
        decimals = 1,
    }
end

local function heat_step(machine: Handle, opts: ThermostatOpts)
    local powered = dock_thermostat.is_powered(machine)
    if opts.state_driven then
        dock_thermostat.sync_appearance(machine, opts, true, nil)
    end
    if not powered then
        return
    end
    local vessel = sim.seat.contents(machine, SEAT)[1]
    if vessel == nil or not vessel.alive then
        return
    end
    local read = sim.matter_read(vessel)
    if read == nil or read.moles <= MOLAR_EPSILON or read.heat_capacity_j_per_k <= 0 then
        return
    end
    local scales = dock_thermostat.read_scales(machine, opts.has_parts)
    local coeff = dock_thermostat.scale_knob(scales, "coeff", opts.coeff)
    local max_k = math.max(TCMB_K, dock_thermostat.scale_knob(scales, "max_k", opts.max_k))
    local target = math.clamp(dock_thermostat.target_k(machine, opts), TCMB_K, max_k)
    local fraction = math.clamp(coeff * CADENCE_SECS, 0, 1)
    local energy = (target - read.temp_k) * read.heat_capacity_j_per_k * fraction
    if math.abs(energy) > MOLAR_EPSILON then
        sim.matter.add_energy({ owner = vessel, joules = energy })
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
            if not machine.alive or not dock_thermostat.is_on(machine, opts) then
                break
            end
            heat_step(machine, opts)
        end
        if tasks[key] == task then
            tasks[key] = nil
        end
        if machine.alive and opts.state_driven then
            dock_thermostat.sync_appearance(machine, opts, false, nil)
        end
    end)
    tasks[key] = task
end

function dock_thermostat.toggle(
    machine: Handle,
    opts: ThermostatOpts,
    at: TileAddress?
): boolean
    local next_on = not dock_thermostat.is_on(machine, opts)
    if opts.pipe_switch then
        sim.property.set({ subject = machine, values = { on = next_on } })
    else
        sim.field.set({ entity = machine, key = ON_FIELD, value = next_on })
    end
    if next_on then
        start_loop(machine, opts)
    else
        stop_loop(machine)
    end
    dock_thermostat.sync_appearance(machine, opts, next_on, nil)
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
    local scales = dock_thermostat.read_scales(machine, opts.has_parts)
    local max_k = math.max(TCMB_K, dock_thermostat.scale_knob(scales, "max_k", opts.max_k))
    local current = math.clamp(dock_thermostat.target_k(machine, opts), TCMB_K, max_k)
    local clamped = math.clamp(typed, TCMB_K, max_k)
    sim.field.set({ entity = machine, key = TARGET_FIELD, value = clamped })
    if clamped ~= current and at ~= nil then
        sim.sound.play({ sound = "click", at = at })
    end
    return clamped
end

return dock_thermostat
