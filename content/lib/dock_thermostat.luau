-- Pack-owned dock thermostat loop, dial state, and part-scale evaluation.
-- Runs tg's `E = (target - T) * coeff * dt * C` (`chem_heater.dm:172`) on a
-- 0.5 s cadence, within what its element can give and bills. No heat is made
-- or lost: heating is electric work, and cooling moves heat into the room.
local dock_thermostat = {}

local ON_FIELD = "lunatic/tfs:dock_on"
local TARGET_FIELD = "lunatic/tfs:dock_target_k"
local SEAT = "dock"
local TCMB_K = 2.7
local CADENCE_SECS = 0.5
local MOLAR_EPSILON = 1e-12
-- Cooling below room temperature works at this share of the Carnot limit,
-- about what a thermoelectric cooler manages.
local COOLING_EFFICIENCY = 0.1
-- The load billed is the average of this many steps, one electrical pass, since
-- a vessel at its setpoint takes heat in bursts. It is rounded up to
-- `BILL_STEP_W`, so it is not rewritten on every step.
local BILLED_STEPS = 4
local BILL_STEP_W = 50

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
    -- The declared layer worn while a vessel is docked.
    loaded_layer: string?,
    -- The machine's own pass calls `heat`; the switch starts no loop here.
    own_loop: boolean?,
    -- An element that cannot cool what stands above its setpoint.
    heat_only: boolean?,
    -- How far under its setpoint the matter may stand before `heat` acts.
    slack_k: number?,
    -- What the element gives at the stock `coeff`, W; `parts.scale` on `coeff`
    -- scales it.
    element_w: number,
    -- Closes tg's share of the gap a step, not all of it, for a gentle arrival.
    eased: boolean?,
}

local tasks: { [string]: Task } = {}
local SCALE_KEYS = { "parts.scale" }
local ON_KEYS = { "on" }
local POWERED_KEYS = { "dock.powered" }
local POWERED_SCALE_KEYS = { "dock.powered", "parts.scale" }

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

local function sync_appearance(machine: Handle, opts: ThermostatOpts, loaded: boolean?): ()
    if not machine.alive or opts.loaded_layer == nil then
        return
    end
    local docked = if loaded ~= nil then loaded else #sim.seat.contents(machine, SEAT) > 0
    sim.appearance.set_layers({
        subject = machine,
        layers = if docked then { opts.loaded_layer } else {},
    })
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

-- Moves up to `most_j` of work's worth of heat out of `body` into the room, and
-- answers the work. A body hotter than the room gives its heat up for nothing;
-- a colder one costs the Carnot work over `COOLING_EFFICIENCY`. All of it, work
-- included, ends in the room's air, so with no air there is no cooling.
local function cool(machine: Handle, body: Handle, temp_k: number, wanted_j: number, most_j: number): number
    local at = machine.tile
    local room = if at ~= nil then sim.matter_read(at.matter) else nil
    if at == nil or room == nil or room.moles <= MOLAR_EPSILON then
        return 0
    end
    local work_per_j = math.max(room.temp_k / temp_k - 1, 0) / COOLING_EFFICIENCY
    local moved_j = math.min(wanted_j, most_j / math.max(work_per_j, 1))
    local work_j = moved_j * work_per_j
    if sim.matter.add_energy({ owner = at.matter, joules = moved_j + work_j }) ~= nil then
        return 0
    end
    sim.matter.add_energy({ owner = body, joules = -moved_j })
    return work_j
end

-- One `CADENCE_SECS` step of `machine`'s thermostat on the matter in `body`,
-- with no power check. A caller may supply its current reading to avoid a
-- second matter read. Answers the electric work it took, J.
local function heat_from_reading(
    machine: Handle,
    body: Handle,
    opts: ThermostatOpts,
    read: MatterRead,
    scales: { [string]: ScaleLaw }?
): number
    local coeff = scale_knob(scales, "coeff", opts.coeff)
    local scaled_max = scale_knob(scales, "max_k", opts.max_k)
    local target = math.clamp(target_k(machine, opts), TCMB_K, math.max(scaled_max, TCMB_K))
    local gap_k = target - read.temp_k
    local slack_k = opts.slack_k or 0
    if math.abs(gap_k) < slack_k then
        return 0
    end
    local share = if opts.eased then math.clamp(coeff * CADENCE_SECS, 0, 1) else 1
    local wanted_j = gap_k * read.heat_capacity_j_per_k * share
    local most_j = opts.element_w * coeff / opts.coeff * CADENCE_SECS
    if wanted_j > MOLAR_EPSILON then
        local given_j = math.min(wanted_j, most_j)
        return if sim.matter.add_energy({ owner = body, joules = given_j }) == nil then given_j else 0
    elseif wanted_j < -MOLAR_EPSILON and opts.heat_only ~= true then
        return cool(machine, body, read.temp_k, -wanted_j, most_j)
    end
    return 0
end

local function heat(
    machine: Handle,
    body: Handle,
    opts: ThermostatOpts,
    reading: MatterRead?
): number
    local read = if reading ~= nil then reading else sim.matter_read(body)
    if read == nil or read.moles <= MOLAR_EPSILON or read.heat_capacity_j_per_k <= 0 then
        return 0
    end
    return heat_from_reading(machine, body, opts, read, read_scales(machine, opts.has_parts))
end
dock_thermostat.heat = heat

-- Records a step's work in `spent`, and answers the load of the last few, W.
function dock_thermostat.billed_w(spent: { number }, work_j: number): number
    spent[#spent + 1] = work_j
    if #spent > BILLED_STEPS then
        table.remove(spent, 1)
    end
    local total_j = 0
    for _, joules in spent do
        total_j += joules
    end
    return math.ceil(total_j / (BILLED_STEPS * CADENCE_SECS) / BILL_STEP_W) * BILL_STEP_W
end

-- The structure's `light` is its element: a load, and no glow of its own.
local function draw(machine: Handle, watts: number): ()
    if watts > 0 then
        sim.light.set({ entity = machine, enabled = true, watts = watts })
    else
        sim.light.set({ entity = machine, enabled = false })
    end
end

local function heat_step(
    machine: Handle,
    opts: ThermostatOpts,
    spent: { number },
    scale_was_needed: boolean
): boolean
    local read_power_and_scale = scale_was_needed and opts.has_parts == true
    local properties = if read_power_and_scale then sim.property.read(machine, POWERED_SCALE_KEYS) else nil
    local powered_row = if properties ~= nil then properties["dock.powered"] :: { value: boolean }? else nil
    local powered = if read_power_and_scale
        then powered_row ~= nil and powered_row.value == true
        else is_powered(machine)
    if not powered then
        table.clear(spent)
        draw(machine, 0)
        return false
    end
    local vessel = sim.seat.contents(machine, SEAT)[1]
    local work_j = 0
    local scale_needed_next = false
    if vessel ~= nil and vessel.alive then
        local reading = sim.matter_read(vessel)
        if reading ~= nil and reading.moles > MOLAR_EPSILON and reading.heat_capacity_j_per_k > 0 then
            if read_power_and_scale then
                local scale_row = if properties ~= nil
                    then properties["parts.scale"] :: { value: { [string]: ScaleLaw }? }?
                    else nil
                local scales = if scale_row ~= nil then scale_row.value else nil
                work_j = heat_from_reading(machine, vessel, opts, reading, scales)
            else
                work_j = heat(machine, vessel, opts, reading)
            end
            scale_needed_next = opts.has_parts == true
        end
    end
    draw(machine, dock_thermostat.billed_w(spent, work_j))
    return scale_needed_next
end

local function stop_loop(machine: Handle)
    local key = tostring(machine)
    local existing = tasks[key]
    if existing ~= nil then
        existing:cancel()
        tasks[key] = nil
        draw(machine, 0)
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
        local spent: { number } = {}
        local scale_was_needed = false
        while true do
            sim.sleep(next_pass_wait())
            if not machine.alive or not is_on(machine, opts) then
                break
            end
            scale_was_needed = heat_step(machine, opts, spent, scale_was_needed)
        end
        if tasks[key] == task then
            tasks[key] = nil
        end
        if machine.alive then
            draw(machine, 0)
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
    sync_appearance(machine, opts)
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
