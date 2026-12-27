-- The pyrolyzer's furnace: what it feeds, how hard it heats, what stops it,
-- and what its panel and an examine say (structures/process/pyrolyzer.luau).
-- What it wears is lib/process/pyrolyzer_look.luau; the cracking itself is
-- in the feedstock reactions. The gas outlet carries the entire blend.
--
-- The furnace admits only the feed its element can flash to the setpoint in
-- the same pass, so naphtha never lingers in the 480-920 K where it chars to
-- ash. Gas leaves by the structure's one-way relief row; solids stay in the
-- chamber, behind the drawer.
local dock = require("@lib/dock")
local open_outlet = require("@lib/process/open_outlet")
local pipe_sides = require("@lib/process/pipe_sides")
local pyrolyzer_feed = require("@lib/process/pyrolyzer_feed")
local pyrolyzer_look = require("@lib/process/pyrolyzer_look")
local ui_label = require("@lib/ui_label")

local pyrolyzer = {}

-- What the furnace is doing, or why it is not.
export type FurnaceStatus =
    "off"
    | "panel_open"
    | "destroyed"
    | "bay_open"
    | "standby"
    | "waiting"
    | "heating"
    | "cracking"
    | "outlet_blocked"
    | "drawer_full"

type PropertyRow = { value: any }
type FurnaceSighting = {
    powered: boolean,
    on: boolean,
    reversed: boolean,
    back_joined: boolean,
    front_joined: boolean,
    bay_open: boolean,
    vessel: Handle?,
}
-- A value just written, which a read in the same handler does not see yet.
type JustSet = { on: boolean?, reversed: boolean?, vessel: "out"? }

local amount_of = pyrolyzer_feed.amount_of
local CARBON_LIMIT_MOL = pyrolyzer_feed.CARBON_LIMIT_MOL
local DREGS_MOL = pyrolyzer_feed.DREGS_MOL
local TARGET_STEP_K = 10.0
-- The pressure switch: feed stops here, and starts again below the share.
local TRIP_KPA = 600.0
local TRIP_RESET_SHARE = 0.8
-- What the brass elbow cools gas to on its way into a docked vessel, K, so it
-- does not char the naphtha waiting there.
local ELBOW_K = 320
-- What the drawer takes before the furnace stops, mL of solids.
local DRAWER_ML = 1000.0
local SERVICE_K = 320.0
local MAX_COOLING_J = 1e6
-- One pellet of resin (items/materials/resin_pellet.luau, as the packager
-- makes it), and the most one press takes.
local PELLET_MOL = 0.1
local PELLETS_PER_PRESS = 10

local SEAT = "dock"
local CHANNEL = "l3"
local PROTOTYPE = "pyrolyzer"

local WATCH_FIELD = "lunatic/tfs:pyrolyzer_watching"
local BAY_FIELD = "lunatic/tfs:pyrolyzer_bay_open"
local STATUS_FIELD = "lunatic/tfs:pyrolyzer_status"

local SEEN_KEYS = { "on", "inverted", "in_kpa", "out_kpa", "dock.powered" }
local LIVE_KEYS = {
    "on",
    "inverted",
    "dock.powered",
    "dock.vessel",
    "in_kpa",
    "in_k",
    "out_kpa",
    "out_k",
    "holding_kpa",
    "rated_kpa",
    "matter.holder",
    "matter.dock",
}
local PANEL_ACTIONS: { [string]: number } = {
    on = 0,
    temperature = 16,
    bay = 0,
    eject = 0,
    take_pellets = 0,
    rake = 0,
    reverse_flow = 0,
}

local MESSAGE = "lunatic/tfs:lib.pyrolyzer."
local STATUS_WORDS: { FurnaceStatus } = {
    "off",
    "panel_open",
    "destroyed",
    "bay_open",
    "standby",
    "waiting",
    "heating",
    "cracking",
    "outlet_blocked",
    "drawer_full",
}
table.freeze(STATUS_WORDS)
local PLAIN_MESSAGES = {
    "flow_west_to_east",
    "flow_east_to_west",
    "flow_north_to_south",
    "flow_south_to_north",
    "flow_set_west_to_east",
    "flow_set_east_to_west",
    "flow_set_north_to_south",
    "flow_set_south_to_north",
    "pellets_waiting",
    "drawer_empty",
    "rake_needs_off",
    "rake_needs_vessel",
    "raked",
    "partial_draw",
    "vessel_full",
    "cooling",
    "fouled",
}

-- Completion receipts only. The actual product balance lives in the holders.
local next_draw = 0
local recipients: { [number]: EntityRef } = {}

local STATE_BY_STATUS: { [FurnaceStatus]: string } = {
    off = "off",
    standby = "standby",
    waiting = "standby",
    heating = "working",
    cracking = "working",
    outlet_blocked = "errored",
    drawer_full = "errored",
}
table.freeze(STATE_BY_STATUS)

pyrolyzer.PROTOTYPE = PROTOTYPE
pyrolyzer.ELEMENT_W = pyrolyzer_feed.ELEMENT_W
pyrolyzer.CHANNEL = CHANNEL
pyrolyzer.WATCH_FIELD = WATCH_FIELD
pyrolyzer.BAY_FIELD = BAY_FIELD
pyrolyzer.TARGET_FIELD = pyrolyzer_feed.TARGET_FIELD
pyrolyzer.FEED_FIELD = pyrolyzer_feed.FEED_FIELD
pyrolyzer.STATUS_FIELD = STATUS_FIELD

-- Every message this module sends, for its fixture to define.
function pyrolyzer.message_keys(): { string }
    local keys: { string } = {}
    for _, word in STATUS_WORDS do
        keys[#keys + 1] = MESSAGE .. "status_" .. word
    end
    for _, word in PLAIN_MESSAGES do
        keys[#keys + 1] = MESSAGE .. word
    end
    return keys
end

local function say(actor: Handle, word: string): ()
    sim.message.send({ recipient = actor, message = sim.msg(MESSAGE .. word, {}) })
end

-- Whether the case is shut and whole, so its controls answer.
function pyrolyzer.is_shut(machine: Handle): boolean
    local state = machine.state
    return state ~= "open" and state ~= "destroyed"
end

local function look_over(machine: Handle, just_set: JustSet?): FurnaceSighting
    local read: any = sim.property.read(machine, SEEN_KEYS) or {}
    local function value(key: string): any
        local row = read[key] :: PropertyRow?
        return if row ~= nil then row.value else nil
    end
    local on = value("on") == true
    local reversed = value("inverted") == true
    local vessel = sim.seat.contents(machine, SEAT)[1]
    if just_set ~= nil then
        if just_set.on ~= nil then
            on = just_set.on == true
        end
        if just_set.reversed ~= nil then
            reversed = just_set.reversed
        end
        if just_set.vessel == "out" then
            vessel = nil
        end
    end
    -- `in` is the back mouth whichever way it flows.
    return {
        powered = value("dock.powered") == true,
        on = on,
        reversed = reversed,
        back_joined = value("in_kpa") ~= nil,
        front_joined = value("out_kpa") ~= nil,
        bay_open = sim.field.get(machine, BAY_FIELD) == true,
        vessel = vessel,
    }
end

local function solids_ml(read: MatterRead): number
    local total = 0
    for _, entry in read.contents do
        total += entry.solid_ml or 0
    end
    return total
end

local function status_of(machine: Handle): FurnaceStatus
    local stored = sim.field.get(machine, STATUS_FIELD)
    return if stored ~= nil then stored :: FurnaceStatus else "standby"
end

-- What the furnace may do now, `heating` standing for "it may fire".
local function permitted(
    machine: Handle,
    state: string?,
    chamber: MatterRead?,
    seen: FurnaceSighting
): (FurnaceStatus, FurnaceStatus?)
    if state == "destroyed" then
        return "destroyed", nil
    elseif state == "open" then
        return "panel_open", nil
    elseif not seen.powered then
        return "off", nil
    elseif seen.bay_open then
        return "bay_open", nil
    elseif not seen.on or chamber == nil then
        return "standby", nil
    end
    local previous = status_of(machine)
    local tripped = previous == "outlet_blocked"
    if chamber.pressure_kpa >= (if tripped then TRIP_KPA * TRIP_RESET_SHARE else TRIP_KPA) then
        return "outlet_blocked", previous
    elseif
        solids_ml(chamber) >= DRAWER_ML
        or amount_of(chamber, "carbon", "solid") >= CARBON_LIMIT_MOL - DREGS_MOL
    then
        return "drawer_full", previous
    end
    return "heating", previous
end

-- The tint of the most plentiful thing in the docked vessel, nil if empty.
local function contents_color(read: MatterRead?): string?
    if read == nil then
        return nil
    end
    local most = DREGS_MOL
    local color: string? = nil
    for id, entry in read.contents do
        local moles = (entry.liquid or 0) + (entry.solid or 0)
        if entry.color ~= nil and moles > most then
            most = moles
            color = if id == "water" then pyrolyzer_look.WATER_TINT else entry.color
        end
    end
    return color
end

local function dress(
    machine: Handle,
    status: FurnaceStatus,
    seen: FurnaceSighting,
    charge: pyrolyzer_feed.Charge,
    state: string?
): pipe_sides.Side
    local current_state = state or "standby"
    if status ~= "panel_open" and status ~= "destroyed" then
        local wanted = if not seen.bay_open
            then STATE_BY_STATUS[status] or "standby"
            elseif seen.vessel ~= nil then "open_beaker"
            else "open_empty"
        if wanted ~= current_state then
            sim.appearance.set_state({ entity = machine, state = wanted })
            current_state = wanted
        end
    end
    local back = pipe_sides.back(machine)
    local west, east = pipe_sides.horizontal(back, seen.back_joined, seen.front_joined)
    pyrolyzer_look.wear(machine, {
        state = current_state,
        powered = seen.powered,
        west_joined = west,
        east_joined = east,
        contents_color = if current_state == "open_beaker" and seen.vessel ~= nil
            then contents_color(charge.vessel_read)
            else nil,
    })
    return back
end

local function panel_view(
    status: FurnaceStatus,
    charge: pyrolyzer_feed.Charge,
    back: pipe_sides.Side,
    bay_open: boolean
): { [string]: any }
    return {
        kind = PROTOTYPE,
        status = status,
        back = back,
        bay_open = bay_open,
        carbon_limit_mol = CARBON_LIMIT_MOL,
        hot_spot_k = charge.hot_spot_k,
        feed = charge.feed,
        target_k = {
            value = charge.target_k,
            min = charge.min_k,
            max = charge.max_k,
            step = TARGET_STEP_K,
            decimals = 0,
        },
        actions = {
            { key = "take_pellets", label = ui_label.pack("lunatic/tfs:action.pyrolyzer.take_pellets") },
            { key = "rake", label = ui_label.pack("lunatic/tfs:action.pyrolyzer.rake") },
            { key = "eject", label = ui_label.pack("lunatic/tfs:action.pyrolyzer.eject") },
            { key = "reverse_flow", label = ui_label.pack("lunatic/tfs:action.reflection_chamber.reverse_flow") },
        },
    }
end

-- Records a status, shows it, and tells open panels when it or `always` says.
local function settle(
    machine: Handle,
    status: FurnaceStatus,
    seen: FurnaceSighting,
    charge: pyrolyzer_feed.Charge,
    always: boolean,
    state: string?,
    previous_status: FurnaceStatus?
): ()
    local changed = if previous_status ~= nil
        then previous_status ~= status
        else status_of(machine) ~= status
    if changed then
        sim.field.set({ entity = machine, key = STATUS_FIELD, value = status })
    end
    local back = dress(machine, status, seen, charge, state)
    if changed or always or charge.changed or status == "cracking" or status == "heating" then
        ui.update_all({
            owner = machine,
            view = panel_view(status, charge, back, seen.bay_open),
            actions = PANEL_ACTIONS,
        })
    end
end

-- Shows a change at once instead of on the next pass. It spends no heat, so
-- a machine that may fire shows what it last did or, if it was idle, waits.
local function refresh(machine: Handle, just_set: JustSet?, raw: string?): ()
    if not machine.alive then
        return
    end
    local seen = look_over(machine, just_set)
    local chamber = sim.matter_read(machine)
    local charge = pyrolyzer_feed.select_charge(machine, chamber, seen.vessel, seen.reversed, raw)
    local state = machine.state
    local status, previous_status = permitted(machine, state, chamber, seen)
    if status == "heating" then
        local last = previous_status or "standby"
        status = if last == "heating" or last == "cracking" then last else "waiting"
    end
    settle(machine, status, seen, charge, true, state, previous_status)
    local at = machine.tile
    if raw ~= nil and charge.changed and at ~= nil then
        sim.sound.play({ sound = "click", at = at })
    end
end

-- One pass; false once there is no furnace left to run.
local function step(machine: Handle): boolean
    if not machine.alive then
        return false
    end
    local seen = look_over(machine)
    local chamber = sim.matter_read(machine)
    local state = machine.state
    local status, previous_status = permitted(machine, state, chamber, seen)
    local charge = pyrolyzer_feed.select_charge(machine, chamber, seen.vessel, seen.reversed)
    if status == "heating" and chamber ~= nil then
        status = pyrolyzer_feed.fire(machine, chamber, seen.vessel, charge)
    end
    local piped = if seen.reversed then seen.back_joined else seen.front_joined
    if chamber ~= nil and not piped and STATE_BY_STATUS[status] ~= nil and seen.on and seen.powered then
        -- Buffered feed transfers land after this callback returns.
        open_outlet.vent(
            machine,
            chamber,
            open_outlet.sink(machine, seen.vessel, charge.vessel_read),
            TRIP_KPA,
            ELBOW_K
        )
    end
    settle(machine, status, seen, charge, false, state, previous_status)
    return status ~= "destroyed"
end

local function ensure_watch(machine: Handle): ()
    if sim.field.get(machine, WATCH_FIELD) == true then
        return
    end
    sim.field.set({ entity = machine, key = WATCH_FIELD, value = true })
    sim.spawn_task(machine, function()
        repeat
            sim.sleep(pyrolyzer_feed.PASS_SECONDS)
        until not step(machine)
    end)
end

function pyrolyzer.on_initialize(ev: EntityInitializeDonePayload): ()
    local machine = ev.entity
    local state = machine.state
    if state == "open_empty" or state == "open_beaker" then
        sim.field.set({ entity = machine, key = BAY_FIELD, value = true })
    end
    ensure_watch(machine)
end

-- A tool's step or a rupture shows at once, and a wreck drops its vessel.
function pyrolyzer.on_changed(ev: StructureChangedPayload): ()
    local machine = ev.structure
    if not machine.alive then
        return
    end
    if ev.state == "destroyed" then
        dock.eject(machine)
        refresh(machine, { vessel = "out" })
    elseif ev.state == "open" or ev.previous == "open" then
        refresh(machine)
    end
end

local function set_bay(machine: Handle, open: boolean, at: TileAddress): ()
    if (sim.field.get(machine, BAY_FIELD) == true) == open then
        return
    end
    sim.field.set({ entity = machine, key = BAY_FIELD, value = open })
    sim.sound.play({ sound = "click", at = at })
end

local function open_panel(machine: Handle, viewer: Handle): ()
    local seen = look_over(machine)
    local charge = pyrolyzer_feed.select_charge(machine, sim.matter_read(machine), seen.vessel, seen.reversed)
    local view = panel_view(status_of(machine), charge, pipe_sides.back(machine), seen.bay_open)
    -- Opening can be the first reading of a new feed between passes.
    -- Existing operators need the same dial and gas warning.
    if charge.changed then
        ui.update_all({ owner = machine, view = view, actions = PANEL_ACTIONS })
    end
    ui.open({
        viewer = viewer,
        owner = machine,
        view = view,
        actions = PANEL_ACTIONS,
        live = { keys = LIVE_KEYS },
    })
end

-- A vessel goes in the bay through its door; the other button works the door;
-- an empty hand opens the panel. Tools fall through to their own steps.
function pyrolyzer.on_use(ev: InteractionUsePayload): boolean
    local machine = ev.subject
    if not pyrolyzer.is_shut(machine) then
        return false
    end
    if ev.gesture == "secondary" then
        set_bay(machine, sim.field.get(machine, BAY_FIELD) ~= true, ev.at)
        refresh(machine)
        return true
    end
    if ev.gesture ~= "primary" then
        return false
    end
    if ev.implement == nil then
        open_panel(machine, ev.actor)
        return true
    end
    return dock.insert(ev)
end

-- A vessel that lands in the bay leaves the door open behind it.
function pyrolyzer.on_transfer(ev: EntityTransferDonePayload): ()
    dock.answer(ev)
    if ev.result ~= "done" then
        return
    end
    local holder = ev.holder
    if holder ~= nil and holder.prototype == PROTOTYPE and ev.seat == SEAT then
        local at = holder.tile
        if at ~= nil then
            set_bay(holder, true, at)
        end
        refresh(holder)
    end
    local from = ev.from_holder
    if from ~= nil and from.prototype == PROTOTYPE and ev.from_seat == SEAT then
        refresh(from)
    end
end

local function take_pellets(machine: Handle, actor: Handle): ()
    local read = sim.matter_read(machine)
    local at = machine.tile
    local resin = if read ~= nil then amount_of(read, "polymer_resin", "solid") else 0
    -- Allow only floating-point accumulation error at a whole pellet.
    local count = (resin + 1e-12) // PELLET_MOL
    if count > PELLETS_PER_PRESS then
        count = PELLETS_PER_PRESS
    end
    if count < 1 or at == nil then
        say(actor, "drawer_empty")
        return
    end
    -- Taken and minted in one transaction: a refused draw mints nothing.
    local refused = sim.matter.extract({
        owner = machine,
        substance = "polymer_resin",
        phases = { "solid" },
        amount = count * PELLET_MOL,
    })
    if refused ~= nil then
        return
    end
    for _ = 1, count do
        sim.entity.spawn({
            definition = "resin_pellet",
            at = at,
            initial = { contents = { { substance = "polymer_resin", mol = PELLET_MOL } } },
        })
    end
    sim.sound.play({ sound = "vend", at = at })
end

-- Rake all solids, including the iron bed. Cool before transferring and
-- leave whatever will not fit behind.
local function rake(machine: Handle, actor: Handle): ()
    local seen = look_over(machine)
    local read = sim.matter_read(machine)
    local vessel = seen.vessel
    if seen.on or (read ~= nil and amount_of(read, "naphtha", "liquid") > DREGS_MOL) then
        say(actor, "rake_needs_off")
        return
    elseif vessel == nil then
        say(actor, "rake_needs_vessel")
        return
    elseif read == nil or solids_ml(read) <= 0 then
        say(actor, "drawer_empty")
        return
    end
    local sink = sim.matter_read(vessel)
    if sink == nil or sink.headspace_l <= 1e-9 then
        say(actor, "vessel_full")
        return
    end
    local heat = (read.temp_k - SERVICE_K) * read.heat_capacity_j_per_k
    if heat > 0 then
        if sim.matter.add_energy({ owner = machine, joules = -heat }) ~= nil then
            return
        end
        if heat > MAX_COOLING_J then
            say(actor, "cooling")
            return
        end
    end
    next_draw += 1
    local refused = sim.matter.transfer({
        from = machine,
        to = vessel,
        phases = { "solid" },
        amount = "all",
        reason = "rake",
        token = next_draw,
    })
    if refused == nil then
        recipients[next_draw] = actor:ref()
    end
end

function pyrolyzer.on_draw(ev: MatterTransferDonePayload): ()
    local id = ev.token
    if type(id) ~= "number" then
        return
    end
    if ev.from ~= nil and ev.result == "done" then
        refresh(ev.from)
    end
    local recipient = recipients[id]
    recipients[id] = nil
    local actor = if recipient ~= nil then sim.resolve(recipient) else nil
    if actor == nil or ev.result ~= "done" then
        return
    end
    if ev.moved <= 0 then
        say(actor, "vessel_full")
    elseif ev.refused > DREGS_MOL then
        say(actor, "partial_draw")
    else
        say(actor, "raked")
    end
end

-- The panel's controls.
function pyrolyzer.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local action, machine, at = ev.action, ev.subject, ev.at
    if PANEL_ACTIONS[action] == nil then
        return { replaced = false }
    end
    if not pyrolyzer.is_shut(machine) then
        return true
    end
    if action == "on" then
        local next_on = not look_over(machine).on
        if sim.property.set({ subject = machine, values = { on = next_on } }) ~= nil then
            return true
        end
        if next_on then
            -- The door is interlocked, so starting shuts it.
            set_bay(machine, false, at)
        end
        sim.sound.play({ sound = "click", at = at })
        refresh(machine, { on = next_on })
    elseif action == "temperature" then
        refresh(machine, nil, ev.value)
    elseif action == "bay" then
        set_bay(machine, sim.field.get(machine, BAY_FIELD) ~= true, at)
        refresh(machine)
    elseif action == "eject" then
        if dock.eject(machine, ev.actor) then
            set_bay(machine, true, at)
        end
    elseif action == "take_pellets" then
        take_pellets(machine, ev.actor)
    elseif action == "rake" then
        rake(machine, ev.actor)
    elseif action == "reverse_flow" then
        local reversed = not look_over(machine).reversed
        if sim.property.set({ subject = machine, values = { inverted = reversed } }) == nil then
            refresh(machine, { reversed = reversed })
            say(ev.actor, "flow_set_" .. pipe_sides.flow(machine, reversed))
        end
    end
    return true
end

-- What it is doing, which side is which, and whether plastic is waiting.
function pyrolyzer.examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local machine = ev.subject
    if machine == nil then
        return { lines = lines }
    end
    local function add(word: string): ()
        local key = MESSAGE .. word
        lines[#lines + 1] = { key = key, message = sim.msg(key, {}) }
    end
    local seen = look_over(machine)
    local read = sim.matter_read(machine)
    local status, previous = permitted(machine, machine.state, read, seen)
    if status == "heating" then
        status = if previous ~= nil then previous else "standby"
    end
    add("status_" .. status)
    if status == "destroyed" then
        return { lines = lines }
    end
    add("flow_" .. pipe_sides.flow(machine, seen.reversed))
    if read == nil then
        return { lines = lines }
    end
    if amount_of(read, "carbon", "solid") >= CARBON_LIMIT_MOL - DREGS_MOL then
        add("fouled")
    end
    if amount_of(read, "polymer_resin", "solid") >= PELLET_MOL then
        add("pellets_waiting")
    end
    return { lines = lines }
end

return pyrolyzer
