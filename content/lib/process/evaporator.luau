-- The evaporator's working pass: what fills its jar, when its element heats,
-- why it stops, and what it says about itself. Gas moves through it by the
-- one-way `atmos.transfers` rows of structures/atmos/evaporator.luau; what it
-- wears is lib/process/evaporator_look.luau.
local dock_panel = require("@lib/dock_panel")
local dock_thermostat = require("@lib/dock_thermostat")
local evaporator_look = require("@lib/process/evaporator_look")
local ignition = require("@lib/ignition")

local evaporator = {}

-- What the panel and the examine line call a machine's condition.
export type EvaporatorStatus =
    "off"
    | "standby"
    | "working"
    | "no_outlet"
    | "pressure"
    | "bay"
    | "open"
    | "destroyed"

type PropertyRow = { value: unknown }
-- The two mouths by what they do now; nil or false with no pipe there.
type Mouths = {
    reversed: boolean,
    west_joined: boolean,
    east_joined: boolean,
    inlet_joined: boolean,
    outlet_joined: boolean,
}
type Condensed = { ml: number, moles: number }
type MatterPhase = "solid" | "liquid" | "gas" | "suspended"

local SEAT = "dock"
local PASS_SECONDS = 0.5
local BAY_FIELD = "lunatic/tfs:evaporator_bay_until"
-- How long the bay door stands open after a vessel goes in or comes out.
local BAY_SECONDS = 1.5
-- The element cuts out at this jar pressure and stays out until the jar is
-- down to the share of it. The jar bursts at `failure.limit_kpa`.
local CUTOUT_KPA = 500
local RESUME_SHARE = 0.8
-- The jar holds 5 L. A vessel may fill it to here, which leaves headspace.
local POUR_TO_ML = 4000
-- The inlet tops the jar up to `FEED_TO_ML` once it is under `FEED_BELOW_ML`.
local FEED_BELOW_ML = 1500
local FEED_TO_ML = 2500
-- Less than this stays where it is.
local LEAST_POURED_ML = 0.05
local LEAST_FED_ML = 1

local CONDUIT = "pipe"
local CHANNEL = "l3"
local CONDENSED: { MatterPhase } = { "solid", "liquid" }
local LIQUID: { MatterPhase } = { "liquid" }
local PORT_KEYS = { "inverted", "in_kpa", "out_kpa" }
local REVERSE_FLOW = "reverse_flow"

-- The stock element at full power, W; a better laser raises it. The structure's
-- `light` block bills what it put in the jar over the last `BILLED_PASSES`, one
-- electrical pass long, because a jar at its setpoint takes heat in bursts. The
-- load is rounded up to `BILL_STEP_W`, so it is not rewritten on every pass.
local ELEMENT_W = 10000
local BILLED_PASSES = 4
local BILL_STEP_W = 200

evaporator.BAY_FIELD = BAY_FIELD

local STATUS_KEY = "lunatic/tfs:lib.evaporator.status_"
local STATUSES: { EvaporatorStatus } = {
    "off",
    "standby",
    "working",
    "no_outlet",
    "pressure",
    "bay",
    "open",
    "destroyed",
}
table.freeze(STATUSES)
local PORTS_WEST_TO_EAST = "lunatic/tfs:lib.evaporator.ports_west_to_east"
local PORTS_EAST_TO_WEST = "lunatic/tfs:lib.evaporator.ports_east_to_west"

function evaporator.message_keys(): { string }
    local keys = { PORTS_WEST_TO_EAST, PORTS_EAST_TO_WEST }
    for _, status in STATUSES do
        keys[#keys + 1] = STATUS_KEY .. status
    end
    return keys
end

local function intact(machine: Handle): boolean
    local state = machine.state
    return state ~= "open" and state ~= "destroyed"
end

-- The machine always faces east, so `in` is the west mouth; `inverted` makes
-- that one the outlet.
local function read_mouths(machine: Handle): Mouths
    local read: { [string]: any } = sim.property.read(machine, PORT_KEYS) or {}
    local inverted = read.inverted :: PropertyRow?
    local west = read.in_kpa :: PropertyRow?
    local east = read.out_kpa :: PropertyRow?
    local reversed = inverted ~= nil and inverted.value == true
    local west_joined = west ~= nil and type(west.value) == "number"
    local east_joined = east ~= nil and type(east.value) == "number"
    return {
        reversed = reversed,
        west_joined = west_joined,
        east_joined = east_joined,
        inlet_joined = if reversed then east_joined else west_joined,
        outlet_joined = if reversed then west_joined else east_joined,
    }
end

function evaporator.status(machine: Handle): EvaporatorStatus
    local state = machine.state
    if state == "errored" then
        return if read_mouths(machine).outlet_joined then "pressure" else "no_outlet"
    elseif state == "open_empty" or state == "open_beaker" then
        return "bay"
    elseif state == "off" or state == "working" or state == "open" or state == "destroyed" then
        return state
    end
    return "standby"
end

-- Why a machine that is switched on may not heat.
local function fault_of(machine: Handle, mouths: Mouths, jar: MatterRead): EvaporatorStatus?
    if not mouths.outlet_joined then
        return "no_outlet"
    end
    local limit = if machine.state == "errored" then CUTOUT_KPA * RESUME_SHARE else CUTOUT_KPA
    return if jar.pressure_kpa >= limit then "pressure" else nil
end

local function condensed(reading: MatterRead): Condensed
    local ml, moles = 0, 0
    for _, entry in reading.contents do
        ml += (entry.liquid_ml or 0) + (entry.solid_ml or 0)
        moles += (entry.liquid or 0) + (entry.solid or 0)
    end
    return { ml = ml, moles = moles }
end

local function liquid(reading: MatterRead): Condensed
    local ml, moles = 0, 0
    for _, entry in reading.contents do
        ml += entry.liquid_ml or 0
        moles += entry.liquid or 0
    end
    return { ml = ml, moles = moles }
end

-- The pipe run the inlet opens into; nil with no length of pipe there.
local function inlet_run(machine: Handle, mouths: Mouths): MatterOwner?
    local tile = machine.tile
    if tile == nil or not mouths.inlet_joined then
        return nil
    end
    local at = ignition.tile_beside(tile, if mouths.reversed then 1 else -1, 0)
    if at == nil then
        return nil
    end
    local pipe = sim.conduit_at(at, CONDUIT, CHANNEL)
    return if pipe ~= nil then at:conduit(pipe.instance) else nil
end

-- Fills the jar: the docked vessel first, then liquid off the inlet run.
-- Nothing is ever handed back to either here.
local function fill_jar(
    machine: Handle,
    mouths: Mouths,
    jar: MatterRead,
    vessel: Handle?,
    held: MatterRead?
): ()
    local jar_ml = condensed(jar).ml
    if vessel ~= nil and held ~= nil then
        local offered = condensed(held)
        local room_ml = POUR_TO_ML - jar_ml
        if offered.ml >= LEAST_POURED_ML and room_ml > LEAST_POURED_ML then
            local share = if room_ml < offered.ml then room_ml / offered.ml else 1
            sim.matter.transfer({
                from = vessel,
                to = machine,
                amount = offered.moles * share,
                phases = CONDENSED,
                reason = "pour",
            })
            jar_ml += offered.ml * share
        end
    end
    if jar_ml >= FEED_BELOW_ML then
        return
    end
    local run = inlet_run(machine, mouths)
    local reading = if run ~= nil then sim.matter_read(run) else nil
    if run == nil or reading == nil then
        return
    end
    local offered = liquid(reading)
    if offered.ml < LEAST_FED_ML then
        return
    end
    local room_ml = FEED_TO_ML - jar_ml
    sim.matter.transfer({
        from = run,
        to = machine,
        amount = offered.moles * (if room_ml < offered.ml then room_ml / offered.ml else 1),
        phases = LIQUID,
        reason = "feed",
    })
end

-- An ejected vessel leaves with what the jar still holds, as far as it fits,
-- so a chemist gets the rest of a batch and its residue back.
local function drain_into_vessel(machine: Handle): ()
    local vessel = sim.seat.contents(machine, SEAT)[1]
    local jar = sim.matter_read(machine)
    local held = if vessel ~= nil and vessel.alive then sim.matter_read(vessel) else nil
    if vessel == nil or jar == nil or held == nil then
        return
    end
    if condensed(jar).ml < LEAST_POURED_ML or held.headspace_l * 1000 < LEAST_POURED_ML then
        return
    end
    sim.matter.transfer({
        from = machine,
        to = vessel,
        amount = "all",
        phases = CONDENSED,
        reason = "pour",
    })
end

-- The one panel control the dock does not know: swaps the inlet and the outlet.
local function reverse_flow(ev: InteractionActPayload): boolean
    if ev.action ~= REVERSE_FLOW then
        return false
    end
    local machine = ev.subject
    local reversed = not read_mouths(machine).reversed
    if sim.property.set({ subject = machine, values = { inverted = reversed } }) == nil then
        sim.sound.play({ sound = "click", at = ev.at })
    end
    return true
end

local THERMOSTAT: dock_thermostat.ThermostatOpts = {
    -- Well above water's boil at one atmosphere, so steam pushes into a line
    -- already at room pressure, and under the 480 K where naphtha chars.
    target_k = 450,
    coeff = 0.1,
    max_k = 1000,
    has_parts = true,
    pipe_switch = true,
    own_loop = true,
    heat_only = true,
    slack_k = 0.5,
    element_w = ELEMENT_W,
}

local PANEL: dock_panel.DockOpts = {
    mode = "flow_dock",
    parts = true,
    actions = {
        { key = REVERSE_FLOW, label = "lunatic/tfs:action.reflection_chamber.reverse_flow" },
    },
    thermostat = THERMOSTAT,
    intact = intact,
    on_eject = drain_into_vessel,
    on_action = reverse_flow,
    status = evaporator.status,
}
evaporator.PANEL = PANEL
evaporator.ELEMENT_W = ELEMENT_W

-- A machine with its panel off, or a wreck.
local function wear_bare(machine: Handle, state: string): ()
    local mouths = read_mouths(machine)
    evaporator_look.wear(machine, {
        state = state,
        powered = false,
        heating_w = 0,
        pipe_west = mouths.west_joined,
        pipe_east = mouths.east_joined,
    })
end

-- Records a pass's `joules` in `given`, and answers the load of the last few, W.
local function billed_w(given: { number }, joules: number): number
    table.insert(given, joules)
    if #given > BILLED_PASSES then
        table.remove(given, 1)
    end
    local total_j = 0
    for _, spent_j in given do
        total_j += spent_j
    end
    return math.ceil(total_j / (BILLED_PASSES * PASS_SECONDS) / BILL_STEP_W) * BILL_STEP_W
end

-- One pass over a machine: settles its state, works it, dresses it. Answers
-- its condition, nil once it can never work again. `given` is the heat of its
-- last passes, nil for a pass that only shows the bay door.
local function pass(machine: Handle, given: { number }?): EvaporatorStatus?
    if not machine.alive or machine.state == "destroyed" then
        return nil
    end
    local was = machine.state
    if was == "open" then
        wear_bare(machine, was)
        return "open"
    end
    local jar = sim.matter_read(machine)
    if jar == nil then
        return "off"
    end
    local vessel = sim.seat.contents(machine, SEAT)[1]
    local held = if vessel ~= nil and vessel.alive then sim.matter_read(vessel) else nil
    local powered = dock_thermostat.is_powered(machine)
    local mouths = read_mouths(machine)
    local bay_until = sim.field.get(machine, BAY_FIELD)

    local status: EvaporatorStatus
    local state: string
    local heating_w = 0
    if given == nil or (type(bay_until) == "number" and sim.tick() < bay_until) then
        status = "bay"
        state = if vessel ~= nil then "open_beaker" else "open_empty"
    elseif not powered then
        status, state = "off", "off"
    elseif not dock_thermostat.is_on(machine, THERMOSTAT) then
        status, state = "standby", "standby"
    else
        local fault = fault_of(machine, mouths, jar)
        if fault ~= nil then
            status, state = fault, "errored"
        else
            status, state = "working", "working"
            fill_jar(machine, mouths, jar, vessel, held)
            heating_w = billed_w(given, dock_thermostat.heat(machine, machine, THERMOSTAT))
        end
    end
    if was ~= state then
        sim.appearance.set_state({ entity = machine, state = state })
    end
    evaporator_look.wear(machine, {
        state = state,
        powered = powered,
        heating_w = heating_w,
        pipe_west = mouths.west_joined,
        pipe_east = mouths.east_joined,
        jar = evaporator_look.liquid_color(jar),
        vessel = evaporator_look.liquid_color(held),
    })
    return status
end

-- `entity.initialize.done`: the machine looks after itself while it stands.
function evaporator.on_initialize(ev: EntityInitializeDonePayload): ()
    local machine = ev.entity
    if not machine.alive then
        return
    end
    sim.spawn_task(machine, function()
        local told: EvaporatorStatus? = nil
        local given: { number } = {}
        while true do
            sim.sleep(PASS_SECONDS)
            local status = pass(machine, given)
            if status == nil then
                return
            end
            if status ~= told then
                dock_panel.refresh(machine, PANEL, status)
                told = status
            end
        end
    end)
end

-- `entity.transfer.done`: the bay door opens for a vessel that went in or out.
function evaporator.on_transfer(ev: EntityTransferDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local machine = if ev.holder ~= nil and ev.seat == SEAT
        then ev.holder
        elseif ev.from_holder ~= nil and ev.from_seat == SEAT then ev.from_holder
        else nil
    if machine == nil or not machine.alive or not intact(machine) then
        return
    end
    sim.field.set({
        entity = machine,
        key = BAY_FIELD,
        value = sim.tick() + sim.ticks(BAY_SECONDS),
    })
    pass(machine, nil)
end

-- `structure.changed`: a machine opened up or burst switches off, and its
-- lamp, liquid and light go with the picture.
function evaporator.on_changed(ev: StructureChangedPayload): ()
    local machine = ev.structure
    local state = ev.state
    if not machine.alive or (state ~= "open" and state ~= "destroyed") then
        return
    end
    if dock_thermostat.is_on(machine, THERMOSTAT) then
        sim.property.set({ subject = machine, values = { on = false } })
    end
    wear_bare(machine, state)
end

-- `examine.lines`: its condition, and which side is which.
function evaporator.examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local machine = ev.subject
    if machine == nil then
        return { lines = lines }
    end
    local status = STATUS_KEY .. evaporator.status(machine)
    lines[#lines + 1] = { key = status, message = sim.msg(status, {}) }
    if machine.state ~= "destroyed" then
        local ports = if read_mouths(machine).reversed then PORTS_EAST_TO_WEST else PORTS_WEST_TO_EAST
        lines[#lines + 1] = { key = ports, message = sim.msg(ports, {}) }
    end
    return { lines = lines }
end

return evaporator
