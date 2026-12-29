-- The electrolyzer's work: a switched-on, powered machine with its bay shut
-- splits one dose a second of liquid water, 2 H2O -> 2 H2 + O2, from the docked
-- beaker or else from the pipe on its inlet side. The gas is made in the
-- machine's own cell, which holds nothing else, and the prototype's one `relief`
-- row lets it out through the outlet mouth and nothing back in. What it wears is
-- lib/process/electrolyzer_look.luau, its window ui/documents/electrolyzer.ts.
local dock = require("@lib/dock")
local water_energy = require("@lib/matter/water_energy")
local inlet = require("@lib/process/inlet")
local open_outlet = require("@lib/process/open_outlet")
local pipe_alternate = require("@lib/pipe_alternate")
local pipe_sides = require("@lib/process/pipe_sides")
local research_awards = require("@lib/research/awards")
local ui_label = require("@lib/ui_label")
local look = require("@lib/process/electrolyzer_look")

local electrolyzer = {}

-- Why the machine is or is not splitting water: a catalog key's last word
-- under `lib.electrolyzer.status_` and `module.electrolyzer.status.`.
export type Status =
    "working"
    | "off"
    | "unpowered"
    | "bay_open"
    | "panel_open"
    | "destroyed"
    | "outlet_full"
    | "not_water"
    | "no_water"

-- The live switch and mouths. A mouth's pressure is nil with nothing joined.
type Mouths = {
    on: boolean,
    powered: boolean,
    inverted: boolean,
    back_kpa: number?,
    front_kpa: number?,
}

-- One place water comes from: what it holds that can be split, at what
-- temperature, and whether something other than water is in it.
type Supply = {
    owner: MatterOwner | Handle,
    water_mol: number,
    ice_mol: number,
    temp_k: number,
    foreign: boolean,
}

-- What one dose takes of a supply, mol, and how warm its gas is.
type Dose = { water_mol: number, ice_mol: number, gas_k: number }

-- `sink` is where the gas goes with no pipe on the outlet; nil with one.
type Survey = {
    state: string,
    status: Status,
    mouths: Mouths,
    bay_open: boolean,
    beaker: MatterRead?,
    supply: Supply?,
    sink: open_outlet.Sink?,
}

-- What a window says that no live property does.
type Panel = { status: Status, bay_open: boolean, draw_w: number, back: pipe_sides.Side }

-- Electric power while splitting, W, all of it spent on the gas: at the thermoneutral
-- voltage (1.48 V) a cell neither warms nor cools. Industrial stacks come
-- close, so no heat reaches the room. Billed as the
-- prototype's `light.watts`, which the look lights only while it works.
electrolyzer.WATTS = 20000
-- The controls and the outlet valve while switched on, W: `atmos.watts`, a
-- ceiling the engine bills by the gas the valve moves.
electrolyzer.CONTROL_W = 100
-- Water split a second, mol, at 298.15 K: 0.070, or 1.25 mL. A mole costs
-- 287.1 kJ there (lib/matter/water_energy.luau) against the real 285.83
-- (CODATA key values, 1989); colder water and ice cost more, hot water less.
electrolyzer.WATER_MOL_PER_S = electrolyzer.WATTS / water_energy.split_j_per_mol("liquid", 298.15, 298.15)
-- How often a machine looks at itself, and how many looks make a dose. A dose
-- writes four ledger rows, so it comes less often than the lamp is checked.
electrolyzer.LOOK_SECONDS = 0.25
electrolyzer.LOOKS_PER_DOSE = 4
-- It stops making gas with the outlet pipe at this pressure, kPa: the ceiling
-- the pack's pumps and filters share, and the relief row's `target_kpa`.
electrolyzer.STOP_KPA = 4500
electrolyzer.BAY_FIELD = "lunatic/tfs:electrolyzer_bay_open"
electrolyzer.WATCH_FIELD = "lunatic/tfs:electrolyzer_watching"
-- The last status its task found. A handler with a player reads this rather
-- than surveying: the engine shows that player no pipe under a floor.
electrolyzer.STATUS_FIELD = "lunatic/tfs:electrolyzer_status"

local HYDROGEN_PER_WATER = 1.0
local OXYGEN_PER_WATER = 0.5
local MELT_K = water_energy.PHASE.melt
local DOSE_J = electrolyzer.WATTS * electrolyzer.LOOK_SECONDS * electrolyzer.LOOKS_PER_DOSE
-- Less water than this is a wet pipe, not a supply, mol.
local LEAST_WATER_MOL = 1e-6
-- Less of anything else than this is dregs, not the wrong input, mol.
local FOREIGN_MOL = 0.01
local SEAT = "dock"
local MOUTH_KEYS = { "on", "powered", "inverted", "in_kpa", "out_kpa" }

local FAULTS: { [Status]: boolean } = {
    outlet_full = true,
    not_water = true,
}
table.freeze(FAULTS)

local STATUSES: { Status } = {
    "working",
    "off",
    "unpowered",
    "bay_open",
    "panel_open",
    "destroyed",
    "outlet_full",
    "not_water",
    "no_water",
}
table.freeze(STATUSES)

local STATUS_LINE = "lunatic/tfs:lib.electrolyzer.status_"
local FLOW_LINE = "lunatic/tfs:lib.electrolyzer.flow_"

local PANEL_LIVE = {
    "on",
    "powered",
    "inverted",
    "in_kpa",
    "out_kpa",
    "dock.vessel",
    "matter.dock",
    "matter.port.back",
    "matter.port.front",
}
local PANEL_ACTIONS: { [string]: number } = { on = 0, eject = 0, bay = 0, reverse_flow = 0 }

local REVERSE: pipe_alternate.Spec = {
    property = "inverted",
    on_message = "lunatic/tfs:structures.electrolyzer.flow_reversed",
    off_message = "lunatic/tfs:structures.electrolyzer.flow_normal",
    fallback_name = "electrolyzer",
}
electrolyzer.REVERSE = REVERSE
electrolyzer.STATUSES = STATUSES

-- The examine lines, for the fixture to define.
function electrolyzer.message_keys(): { string }
    local keys: { string } = {}
    for _, flow in pipe_sides.FLOWS do
        keys[#keys + 1] = FLOW_LINE .. flow
    end
    for _, status in STATUSES do
        keys[#keys + 1] = STATUS_LINE .. status
    end
    return keys
end

local function bay_open(machine: Handle): boolean
    return sim.field.get(machine, electrolyzer.BAY_FIELD) == true
end

-- Shut away from hands: the panel is off, or there is only wreckage.
local function out_of_service(machine: Handle): boolean
    local state = machine.state
    return state == "open" or state == "destroyed"
end

-- A tool or a burst changes the state between two looks, so those two
-- statuses come from it.
local function last_status(machine: Handle): Status
    local state = machine.state
    if state == "destroyed" then
        return "destroyed"
    elseif state == "open" then
        return "panel_open"
    end
    local stored = sim.field.get(machine, electrolyzer.STATUS_FIELD)
    return if stored ~= nil then stored else "off"
end

local function flag(rows: { [string]: any }, key: string): boolean
    local row = rows[key]
    return row ~= nil and row.value == true
end

local function pressure(rows: { [string]: any }, key: string): number?
    local row = rows[key]
    local value = if row ~= nil then row.value else nil
    return if type(value) == "number" then value else nil
end

-- `in` is the back mouth whichever way it flows.
local function read_mouths(machine: Handle): Mouths
    local rows: { [string]: any } = sim.property.read(machine, MOUTH_KEYS) or {}
    return {
        on = flag(rows, "on"),
        powered = flag(rows, "powered"),
        inverted = flag(rows, "inverted"),
        back_kpa = pressure(rows, "in_kpa"),
        front_kpa = pressure(rows, "out_kpa"),
    }
end

-- Gas is never the wrong input: a beaker holds the room's air, and so does a
-- pipe nobody has filled yet.
local function supply_of(owner: MatterOwner | Handle, read: MatterRead): Supply
    local water, ice, foreign = 0, 0, 0
    for key, entry in read.contents do
        if key == "water" then
            water = entry.liquid or 0
            ice = entry.solid or 0
        else
            foreign += (entry.solid or 0) + (entry.liquid or 0)
        end
    end
    return {
        owner = owner,
        water_mol = water,
        ice_mol = ice,
        temp_k = read.temp_k,
        foreign = foreign >= FOREIGN_MOL,
    }
end

local function has_water(supply: Supply): boolean
    return supply.water_mol + supply.ice_mol > LEAST_WATER_MOL
end

-- What one dose's energy splits: water first, then ice with what is left.
local function dose_of(supply: Supply): Dose
    local temp_k = supply.temp_k
    -- Ice is warmed to its melting point on the way.
    local gas_k = if supply.ice_mol > 0 then math.max(temp_k, MELT_K) else temp_k
    local water_j_per_mol = water_energy.split_j_per_mol("liquid", temp_k, gas_k)
    local water = math.min(supply.water_mol, DOSE_J / water_j_per_mol)
    local left_j = DOSE_J - water * water_j_per_mol
    local ice_j_per_mol = water_energy.split_j_per_mol("solid", temp_k, gas_k)
    return {
        water_mol = water,
        ice_mol = math.min(supply.ice_mol, left_j / ice_j_per_mol),
        gas_k = gas_k,
    }
end

-- The first supply with water in it, beaker before pipe; else whichever holds
-- something that is not water, so the machine can say so.
local function find_supply(machine: Handle, mouths: Mouths, beaker: Handle?, held: MatterRead?): Supply?
    local wrong: Supply? = nil
    if beaker ~= nil and held ~= nil then
        local supply = supply_of(beaker, held)
        if has_water(supply) then
            return supply
        end
        wrong = if supply.foreign then supply else nil
    end
    local run = inlet.run(machine, mouths.inverted)
    local piped = if run ~= nil then sim.matter_read(run) else nil
    if run ~= nil and piped ~= nil then
        local supply = supply_of(run, piped)
        if has_water(supply) or (wrong == nil and supply.foreign) then
            return supply
        end
    end
    return wrong
end

local function outlet_kpa(mouths: Mouths): number?
    return if mouths.inverted then mouths.back_kpa else mouths.front_kpa
end

local function judge(
    state: string,
    mouths: Mouths,
    bay_is_open: boolean,
    supply: Supply?,
    sink: open_outlet.Sink?
): Status
    if state == "destroyed" then
        return "destroyed"
    elseif state == "open" then
        return "panel_open"
    elseif bay_is_open then
        return "bay_open"
    elseif not mouths.powered then
        return "unpowered"
    elseif not mouths.on then
        return "off"
    end
    local piped_kpa = outlet_kpa(mouths)
    local full = if piped_kpa ~= nil
        then piped_kpa >= electrolyzer.STOP_KPA
        else open_outlet.is_full(sink, electrolyzer.STOP_KPA)
    if full then
        return "outlet_full"
    elseif supply == nil then
        return "no_water"
    end
    return if has_water(supply) then "working" else "not_water"
end

local function survey(machine: Handle): Survey
    local mouths = read_mouths(machine)
    local beaker = sim.seat.contents(machine, SEAT)[1]
    local held = if beaker ~= nil then sim.matter_read(beaker) else nil
    local supply = find_supply(machine, mouths, beaker, held)
    local sink = if outlet_kpa(mouths) == nil
        then open_outlet.sink(machine, beaker, held)
        else nil
    local state = machine.state or "standby"
    local bay_is_open = bay_open(machine)
    return {
        state = state,
        status = judge(state, mouths, bay_is_open, supply, sink),
        mouths = mouths,
        bay_open = bay_is_open,
        beaker = held,
        supply = supply,
        sink = sink,
    }
end

-- Splits up to one dose. The water passes through the cell only within this
-- one transaction, so none is ever there to leave with the gas, and the dose
-- is what the supply was just read to hold, so the gas matches it.
local function split(machine: Handle, supply: Supply): ()
    local dose = dose_of(supply)
    local water = 0
    local function take(moles: number, phase: "liquid" | "solid"): ()
        if
            moles > 0
            and sim.matter.transfer({
                from = supply.owner,
                to = machine,
                amount = moles,
                phases = { phase },
                substance = "water",
                reason = "electrolysis",
            }) == nil
        then
            water += moles
        end
    end
    take(dose.water_mol, "liquid")
    take(dose.ice_mol, "solid")
    if water <= 0 then
        return
    end
    sim.matter.extract({
        owner = machine,
        amount = water,
        phases = { "solid", "liquid", "gas" },
        substance = "water",
    })
    sim.matter.deposit({
        owner = machine,
        substance = "hydrogen",
        moles = water * HYDROGEN_PER_WATER,
        temp_k = dose.gas_k,
    })
    sim.matter.deposit({
        owner = machine,
        substance = "o2",
        moles = water * OXYGEN_PER_WATER,
        temp_k = dose.gas_k,
    })
    research_awards.record_progress("sci_electrolyzer_split", water, {
        site = machine.tile,
        target_key = tostring(machine),
    })
end

-- The state a survey puts the machine in; nil where a tool or a rupture did.
local function wanted_state(found: Survey): string?
    local status = found.status
    if status == "destroyed" or status == "panel_open" then
        return nil
    elseif status == "bay_open" then
        return if found.beaker ~= nil then "open_beaker" else "open_empty"
    elseif status == "unpowered" then
        return "off"
    elseif status == "working" then
        return "working"
    end
    return if FAULTS[status] then "errored" else "standby"
end

-- The controls draw while it is on, the cell only while it splits water.
local function panel_of(back: pipe_sides.Side, status: Status, mouths: Mouths, bay_is_open: boolean): Panel
    local draw_w = if mouths.on and mouths.powered then electrolyzer.CONTROL_W else 0
    if status == "working" then
        draw_w += electrolyzer.WATTS
    end
    return { status = status, bay_open = bay_is_open, draw_w = draw_w, back = back }
end

local function view(panel: Panel): JsonObjectInput
    return {
        kind = "electrolyzer",
        status = panel.status,
        fault = FAULTS[panel.status] == true,
        bay_open = panel.bay_open,
        draw_w = panel.draw_w,
        back = panel.back,
        water_mol_per_s = if panel.status == "working" then electrolyzer.WATER_MOL_PER_S else 0,
        actions = {
            {
                key = "bay",
                label = ui_label.pack(
                    if panel.bay_open
                        then "lunatic/tfs:action.electrolyzer.close_bay"
                        else "lunatic/tfs:action.electrolyzer.open_bay"
                ),
            },
            {
                key = "reverse_flow",
                label = ui_label.pack("lunatic/tfs:action.electrolyzer.reverse_flow"),
            },
        },
    }
end

local function wear(machine: Handle, state: string, mouths: Mouths, beaker: MatterRead?): pipe_sides.Side
    local back = pipe_sides.back(machine)
    local west, east = pipe_sides.horizontal(back, mouths.back_kpa ~= nil, mouths.front_kpa ~= nil)
    look.wear(machine, {
        state = state,
        powered = mouths.powered,
        pipe_west = west,
        pipe_east = east,
        beaker = beaker,
    })
    return back
end

-- Brings the machine's state, layers and open windows up to date; returns
-- what its windows now say.
local function show(machine: Handle, found: Survey, shown: Panel?): Panel
    local state = found.state
    local wanted = wanted_state(found) or state
    if wanted ~= state then
        sim.appearance.set_state({ entity = machine, state = wanted })
    end
    local back = wear(machine, wanted, found.mouths, found.beaker)
    local panel = panel_of(back, found.status, found.mouths, found.bay_open)
    if
        shown ~= nil
        and shown.status == panel.status
        and shown.bay_open == panel.bay_open
        and shown.draw_w == panel.draw_w
        and shown.back == panel.back
    then
        return shown
    end
    sim.field.set({ entity = machine, key = electrolyzer.STATUS_FIELD, value = panel.status })
    ui.update_all({ owner = machine, view = view(panel), actions = PANEL_ACTIONS })
    return panel
end

local function watch(machine: Handle): ()
    local shown: Panel? = nil
    local looks = 0
    while machine.alive do
        local found = survey(machine)
        shown = show(machine, found, shown)
        if found.status == "destroyed" then
            sim.field.set({ entity = machine, key = electrolyzer.WATCH_FIELD, value = false })
            return
        end
        local cell = if found.sink ~= nil and found.mouths.on and found.mouths.powered and not found.bay_open
            then sim.matter_read(machine)
            else nil
        if cell ~= nil then
            open_outlet.vent(machine, cell, found.sink, electrolyzer.STOP_KPA)
        end
        -- A dose follows the whole second of power that pays for it.
        if found.status == "working" and found.supply ~= nil then
            if looks >= electrolyzer.LOOKS_PER_DOSE then
                split(machine, found.supply)
                looks = 0
            end
            looks += 1
        else
            looks = 0
        end
        sim.sleep(electrolyzer.LOOK_SECONDS)
    end
end

-- A map may place one with its bay open.
function electrolyzer.on_initialize(ev: EntityInitializeDonePayload): ()
    local machine = ev.entity
    local state = machine.state
    if state == "open_empty" or state == "open_beaker" then
        sim.field.set({ entity = machine, key = electrolyzer.BAY_FIELD, value = true })
    end
    if sim.field.get(machine, electrolyzer.WATCH_FIELD) ~= true then
        sim.field.set({ entity = machine, key = electrolyzer.WATCH_FIELD, value = true })
        sim.spawn_task(machine, function()
            watch(machine)
        end)
    end
end

-- A machine taken apart or burst sheds its lamps with the picture; the task
-- shows every other change at its next look.
function electrolyzer.on_changed(ev: StructureChangedPayload): ()
    local machine, state = ev.structure, ev.state
    if machine.alive and (state == "open" or state == "destroyed") then
        wear(machine, state, read_mouths(machine), nil)
    end
end

local function set_bay(machine: Handle, open: boolean, at: TileAddress): ()
    sim.field.set({ entity = machine, key = electrolyzer.BAY_FIELD, value = open })
    sim.sound.play({ sound = "click", at = at })
end

-- A vessel goes in the bay, opening it; it stays open until it is shut.
local function load_bay(ev: InteractionUsePayload): boolean
    local machine = ev.subject
    if out_of_service(machine) then
        return false
    end
    local vacant = #sim.seat.contents(machine, SEAT) == 0
    if not dock.insert(ev) then
        return false
    end
    if vacant and not bay_open(machine) then
        set_bay(machine, true, ev.at)
    end
    return true
end

-- A secondary click works the bay door. On a primary one a multitool swaps
-- the pipes, a vessel goes in and a bare hand opens the window.
function electrolyzer.on_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local machine = ev.subject
    if ev.gesture == "secondary" then
        if out_of_service(machine) then
            return { replaced = false }
        end
        set_bay(machine, not bay_open(machine), ev.at)
        return true
    elseif ev.gesture ~= "primary" or machine.state == "destroyed" then
        return { replaced = false }
    elseif pipe_alternate.toggle(ev, REVERSE) then
        return true
    elseif ev.implement ~= nil then
        return if load_bay(ev) then true else { replaced = false }
    end
    ui.open({
        viewer = ev.actor,
        owner = machine,
        view = view(panel_of(pipe_sides.back(machine), last_status(machine), read_mouths(machine), bay_open(machine))),
        actions = PANEL_ACTIONS,
        live = { keys = PANEL_LIVE },
    })
    return true
end

function electrolyzer.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local machine, action = ev.subject, ev.action
    if PANEL_ACTIONS[action] == nil then
        return { replaced = false }
    elseif out_of_service(machine) then
        return true
    end
    if action == "bay" then
        set_bay(machine, not bay_open(machine), ev.at)
    elseif action == "eject" then
        if dock.eject(machine, ev.actor) and not bay_open(machine) then
            set_bay(machine, true, ev.at)
        end
    else
        local mouths = read_mouths(machine)
        local values = if action == "on" then { on = not mouths.on } else { inverted = not mouths.inverted }
        if sim.property.set({ subject = machine, values = values }) == nil then
            sim.sound.play({ sound = "click", at = ev.at })
        end
    end
    return true
end

function electrolyzer.examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local machine = ev.subject
    if machine == nil then
        return { lines = lines }
    end
    local status = last_status(machine)
    local line = STATUS_LINE .. status
    lines[#lines + 1] = { key = line, message = sim.msg(line, {}) }
    if status ~= "destroyed" then
        local flow = FLOW_LINE .. pipe_sides.flow(machine, read_mouths(machine).inverted)
        lines[#lines + 1] = { key = flow, message = sim.msg(flow, {}) }
    end
    return { lines = lines }
end

return electrolyzer
