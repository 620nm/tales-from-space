-- The pyrolyzer's furnace: what it feeds, how hard it heats, what stops it,
-- and what its panel and an examine say (structures/process/pyrolyzer.luau).
-- What it wears is lib/process/pyrolyzer_look.luau; the cracking itself is
-- reactions/naphtha_cracking.luau.
--
-- The furnace admits only the feed its element can flash to the setpoint in
-- the same pass, so naphtha never lingers in the 480-920 K where it chars to
-- ash. Gas leaves by the structure's one-way relief row; solids stay in the
-- chamber, behind the drawer.
local dock = require("@lib/dock")
local open_outlet = require("@lib/process/open_outlet")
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
type FeedRow = {
    substance: string,
    phase: "liquid" | "gas",
    -- The registry's `cv`, J/(mol K): what a mole takes to warm.
    cv: number,
    needs_iron: boolean,
}
type FoundFeed = { row: FeedRow, from: MatterOwner | Handle, moles: number, temp_k: number }
type FurnaceSighting = {
    powered: boolean,
    on: boolean,
    reversed: boolean,
    west_joined: boolean,
    east_joined: boolean,
    bay_open: boolean,
    vessel: Handle?,
}
-- A value just written, which a read in the same handler does not see yet.
type JustSet = { on: boolean?, vessel: "in" | "out" | nil }

local PASS_SECONDS = 0.5
-- The element's draw, W. The structure's `light` block bills it while lit.
local ELEMENT_W = 3000.0
-- The dial, K. Coil outlets of naphtha steam crackers run 1053-1138 K; below
-- 1050 K the reaction slows.
local TARGET_K = 1100.0
local MIN_TARGET_K = 1000.0
local MAX_TARGET_K = 1150.0
local TARGET_STEP_K = 10.0
-- Feed waits until the charge is this near the setpoint, and a charge nearer
-- than the hold is not reheated.
local FEED_SLACK_K = 25.0
local HOLD_SLACK_K = 5.0
-- The most one pass admits, whatever the arithmetic says.
local MAX_DOSE_MOL = 0.25
-- Less feed than this is an empty source.
local FEED_FLOOR_MOL = 1e-4
-- The pressure switch: feed stops here, and starts again below the share.
local TRIP_KPA = 600.0
local TRIP_RESET_SHARE = 0.8
-- What the brass elbow cools gas to on its way into a docked vessel, K, so it
-- does not char the naphtha waiting there.
local ELBOW_K = 320
-- What the drawer takes before the furnace stops, mL of solids.
local DRAWER_ML = 1000.0
-- Raked solids leave at this, K; `sim.matter.add_energy` moves at most 1 MJ
-- a call, more than a full drawer holds over it.
local RAKED_K = 320.0
-- The iron the bed takes from a docked vessel, and the least that cracks
-- methane (reactions/organics/methane_pyrolysis.luau).
local BED_IRON_MOL = 0.5
local CATALYST_IRON_MOL = 0.025
-- One pellet of resin (items/materials/resin_pellet.luau, as the packager
-- makes it), and the most one press takes.
local PELLET_MOL = 0.1
local PELLETS_PER_PRESS = 10
local DREGS_MOL = 1e-6

local FEEDS: { FeedRow } = {
    { substance = "naphtha", phase = "liquid", cv = 100.0, needs_iron = false },
    { substance = "methane", phase = "gas", cv = 27.4, needs_iron = true },
}
table.freeze(FEEDS)

local SEAT = "dock"
local CONDUIT = "pipe"
local CHANNEL = "l3"
local PROTOTYPE = "pyrolyzer"

local WATCH_FIELD = "lunatic/tfs:pyrolyzer_watching"
local BAY_FIELD = "lunatic/tfs:pyrolyzer_bay_open"
local TARGET_FIELD = "lunatic/tfs:pyrolyzer_target_k"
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
    "flow_set_west_to_east",
    "flow_set_east_to_west",
    "pellets_waiting",
    "drawer_empty",
    "rake_needs_off",
    "rake_needs_vessel",
    "raked",
}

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
pyrolyzer.ELEMENT_W = ELEMENT_W
pyrolyzer.CHANNEL = CHANNEL
pyrolyzer.WATCH_FIELD = WATCH_FIELD
pyrolyzer.BAY_FIELD = BAY_FIELD
pyrolyzer.TARGET_FIELD = TARGET_FIELD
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

local function target_k(machine: Handle): number
    local stored = sim.field.get(machine, TARGET_FIELD)
    return if type(stored) == "number" then stored else TARGET_K
end

local function amount_of(read: MatterRead, substance: string, phase: "solid" | "liquid" | "gas"): number
    local entry = read.contents[substance]
    if entry == nil then
        return 0
    end
    if phase == "solid" then
        return entry.solid or 0
    elseif phase == "liquid" then
        return entry.liquid or 0
    end
    return entry.gas or 0
end

local function look_over(machine: Handle, just_set: JustSet?): FurnaceSighting
    local read: any = sim.property.read(machine, SEEN_KEYS) or {}
    local function value(key: string): any
        local row = read[key] :: PropertyRow?
        return if row ~= nil then row.value else nil
    end
    local on = value("on") == true
    local vessel = sim.seat.contents(machine, SEAT)[1]
    if just_set ~= nil then
        if just_set.on ~= nil then
            on = just_set.on == true
        end
        if just_set.vessel == "out" then
            vessel = nil
        end
    end
    -- The machine always faces east, so `in` is the west mouth.
    return {
        powered = value("dock.powered") == true,
        on = on,
        reversed = value("inverted") == true,
        west_joined = value("in_kpa") ~= nil,
        east_joined = value("out_kpa") ~= nil,
        bay_open = sim.field.get(machine, BAY_FIELD) == true,
        vessel = vessel,
    }
end

-- The run at the inlet, or nil for none. A run is named by the tile a length
-- of it lies on, so a mouth joined straight to another machine feeds nothing.
local function inlet_run(machine: Handle, seen: FurnaceSighting): MatterOwner?
    local joined = if seen.reversed then seen.east_joined else seen.west_joined
    local at = machine.tile
    if not joined or at == nil then
        return nil
    end
    local tile = sim.map_tile(at, at.x + (if seen.reversed then 1 else -1), at.y, at.z)
    if tile == nil then
        return nil
    end
    local pipe = sim.conduit_at(tile, CONDUIT, CHANNEL)
    return if pipe ~= nil then tile:conduit(pipe.instance) else nil
end

local function feed_in(source: MatterOwner | Handle, iron: boolean): FoundFeed?
    local read = sim.matter_read(source)
    if read == nil then
        return nil
    end
    for _, row in FEEDS do
        if iron or not row.needs_iron then
            local moles = amount_of(read, row.substance, row.phase)
            if moles >= FEED_FLOOR_MOL then
                return { row = row, from = source, moles = moles, temp_k = read.temp_k }
            end
        end
    end
    return nil
end

-- The docked vessel first, then the inlet.
local function find_feed(machine: Handle, seen: FurnaceSighting, iron: boolean): FoundFeed?
    local vessel = seen.vessel
    if vessel ~= nil then
        local docked = feed_in(vessel, iron)
        if docked ~= nil then
            return docked
        end
    end
    local run = inlet_run(machine, seen)
    return if run ~= nil then feed_in(run, iron) else nil
end

-- Iron in the docked vessel becomes the furnace's bed; whether any went in.
local function charge_bed(machine: Handle, vessel: Handle, held: number): boolean
    local read = sim.matter_read(vessel)
    if read == nil then
        return false
    end
    local wanted = BED_IRON_MOL - held
    local moles = amount_of(read, "iron", "solid")
    if wanted <= DREGS_MOL or moles <= DREGS_MOL then
        return false
    end
    sim.matter.transfer({
        from = vessel,
        to = machine,
        substance = "iron",
        phases = { "solid" },
        amount = if moles < wanted then moles else wanted,
        reason = "charge",
    })
    return true
end

-- Spends one pass of the element: reheats the charge, then admits the feed
-- what is left can bring to the setpoint. Answers what that was.
local function fire(machine: Handle, chamber: MatterRead, seen: FurnaceSighting): FurnaceStatus
    local target = target_k(machine)
    local budget_j = ELEMENT_W * PASS_SECONDS
    local spent_j = 0.0
    if chamber.moles > DREGS_MOL and chamber.temp_k < target - HOLD_SLACK_K then
        local short_j = (target - chamber.temp_k) * chamber.heat_capacity_j_per_k
        spent_j = if short_j < budget_j then short_j else budget_j
        if short_j - spent_j > FEED_SLACK_K * chamber.heat_capacity_j_per_k then
            sim.matter.add_energy({ owner = machine, joules = spent_j })
            return "heating"
        end
    end
    local iron = amount_of(chamber, "iron", "solid")
    local uncracked = amount_of(chamber, "naphtha", "liquid") > FEED_FLOOR_MOL
    -- Iron goes in cold, so it never shares a pass with naphtha.
    if seen.vessel ~= nil and not uncracked and charge_bed(machine, seen.vessel, iron) then
        return "heating"
    end
    local feed = find_feed(machine, seen, iron >= CATALYST_IRON_MOL)
    if feed ~= nil then
        local dose = if feed.moles < MAX_DOSE_MOL then feed.moles else MAX_DOSE_MOL
        local warm_j = (target - feed.temp_k) * feed.row.cv
        if warm_j > 0 then
            local affordable = (budget_j - spent_j) / warm_j
            if affordable < dose then
                dose = affordable
            end
            spent_j += dose * warm_j
        end
        if dose > 0 then
            sim.matter.transfer({
                from = feed.from,
                to = machine,
                substance = feed.row.substance,
                phases = { feed.row.phase },
                amount = dose,
                reason = "feed",
            })
        end
    end
    if spent_j > 0 then
        sim.matter.add_energy({ owner = machine, joules = spent_j })
    end
    if feed ~= nil or uncracked then
        return "cracking"
    end
    return if spent_j > 0 then "heating" else "waiting"
end

local function solids_ml(read: MatterRead): number
    local total = 0
    for _, entry in read.contents do
        total += entry.solid_ml or 0
    end
    return total
end

-- What the furnace may do now, `heating` standing for "it may fire".
local function permitted(
    machine: Handle,
    chamber: MatterRead?,
    seen: FurnaceSighting
): FurnaceStatus
    local state = machine.state
    if state == "destroyed" then
        return "destroyed"
    elseif state == "open" then
        return "panel_open"
    elseif not seen.powered then
        return "off"
    elseif seen.bay_open then
        return "bay_open"
    elseif not seen.on or chamber == nil then
        return "standby"
    end
    local tripped = sim.field.get(machine, STATUS_FIELD) == "outlet_blocked"
    if chamber.pressure_kpa >= (if tripped then TRIP_KPA * TRIP_RESET_SHARE else TRIP_KPA) then
        return "outlet_blocked"
    elseif solids_ml(chamber) >= DRAWER_ML then
        return "drawer_full"
    end
    return "heating"
end

-- The tint of the most plentiful thing in the docked vessel, nil if empty.
local function contents_color(vessel: Handle): string?
    local read = sim.matter_read(vessel)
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

local function dress(machine: Handle, status: FurnaceStatus, seen: FurnaceSighting): ()
    local state = machine.state or "standby"
    if status ~= "panel_open" and status ~= "destroyed" then
        local wanted = if not seen.bay_open
            then STATE_BY_STATUS[status] or "standby"
            elseif seen.vessel ~= nil then "open_beaker"
            else "open_empty"
        if wanted ~= state then
            sim.appearance.set_state({ entity = machine, state = wanted })
            state = wanted
        end
    end
    pyrolyzer_look.wear(machine, {
        state = state,
        powered = seen.powered,
        west_joined = seen.west_joined,
        east_joined = seen.east_joined,
        contents_color = if state == "open_beaker" and seen.vessel ~= nil
            then contents_color(seen.vessel)
            else nil,
    })
end

local function panel_view(machine: Handle, status: FurnaceStatus): { [string]: any }
    return {
        kind = PROTOTYPE,
        status = status,
        bay_open = sim.field.get(machine, BAY_FIELD) == true,
        target_k = {
            value = target_k(machine),
            min = MIN_TARGET_K,
            max = MAX_TARGET_K,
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

local function status_of(machine: Handle): FurnaceStatus
    local stored = sim.field.get(machine, STATUS_FIELD)
    return if stored ~= nil then stored :: FurnaceStatus else "standby"
end

-- Records a status, shows it, and tells open panels when it or `always` says.
local function settle(
    machine: Handle,
    status: FurnaceStatus,
    seen: FurnaceSighting,
    always: boolean
): ()
    local changed = status_of(machine) ~= status
    if changed then
        sim.field.set({ entity = machine, key = STATUS_FIELD, value = status })
    end
    dress(machine, status, seen)
    if changed or always then
        ui.update_all({
            owner = machine,
            view = panel_view(machine, status),
            actions = PANEL_ACTIONS,
        })
    end
end

-- Shows a change at once instead of on the next pass. It spends no heat, so
-- a machine that may fire shows what it last did or, if it was idle, waits.
local function refresh(machine: Handle, just_set: JustSet?): ()
    if not machine.alive then
        return
    end
    local seen = look_over(machine, just_set)
    local status = permitted(machine, sim.matter_read(machine), seen)
    if status == "heating" then
        local last = status_of(machine)
        status = if last == "heating" or last == "cracking" then last else "waiting"
    end
    settle(machine, status, seen, true)
end

-- One pass; false once there is no furnace left to run.
local function step(machine: Handle): boolean
    if not machine.alive then
        return false
    end
    local seen = look_over(machine)
    local chamber = sim.matter_read(machine)
    local status = permitted(machine, chamber, seen)
    local piped = if seen.reversed then seen.west_joined else seen.east_joined
    if chamber ~= nil and not piped and STATE_BY_STATUS[status] ~= nil and seen.on and seen.powered then
        open_outlet.vent(machine, chamber, open_outlet.sink(machine, seen.vessel), TRIP_KPA, ELBOW_K)
    end
    if status == "heating" and chamber ~= nil then
        status = fire(machine, chamber, seen)
    end
    settle(machine, status, seen, false)
    return status ~= "destroyed"
end

local function ensure_watch(machine: Handle): ()
    if sim.field.get(machine, WATCH_FIELD) == true then
        return
    end
    sim.field.set({ entity = machine, key = WATCH_FIELD, value = true })
    sim.spawn_task(machine, function()
        repeat
            sim.sleep(PASS_SECONDS)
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
    ui.open({
        viewer = viewer,
        owner = machine,
        view = panel_view(machine, status_of(machine)),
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
    local count = (resin + DREGS_MOL) // PELLET_MOL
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

-- Everything solid goes cold into the docked vessel, the iron bed with it.
local function rake(machine: Handle, actor: Handle): ()
    local seen = look_over(machine)
    local read = sim.matter_read(machine)
    if seen.on or (read ~= nil and amount_of(read, "naphtha", "liquid") > FEED_FLOOR_MOL) then
        say(actor, "rake_needs_off")
        return
    elseif seen.vessel == nil then
        say(actor, "rake_needs_vessel")
        return
    elseif read == nil or solids_ml(read) <= 0 then
        say(actor, "drawer_empty")
        return
    end
    if read.temp_k > RAKED_K then
        sim.matter.add_energy({
            owner = machine,
            joules = (RAKED_K - read.temp_k) * read.heat_capacity_j_per_k,
        })
    end
    sim.matter.transfer({
        from = machine,
        to = seen.vessel,
        phases = { "solid" },
        amount = "all",
        reason = "rake",
    })
    say(actor, "raked")
end

local function set_target(machine: Handle, raw: string?, at: TileAddress): ()
    local typed = if raw ~= nil then tonumber(raw) else nil
    if typed == nil or typed ~= typed then
        return
    end
    local clamped = if typed < MIN_TARGET_K
        then MIN_TARGET_K
        elseif typed > MAX_TARGET_K then MAX_TARGET_K
        else typed
    if clamped ~= target_k(machine) then
        sim.field.set({ entity = machine, key = TARGET_FIELD, value = clamped })
        sim.sound.play({ sound = "click", at = at })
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
        set_target(machine, ev.value, at)
        refresh(machine)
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
            say(ev.actor, if reversed then "flow_set_east_to_west" else "flow_set_west_to_east")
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
    local status = permitted(machine, read, seen)
    if status == "heating" then
        status = status_of(machine)
    end
    add("status_" .. status)
    if status == "destroyed" then
        return { lines = lines }
    end
    add(if seen.reversed then "flow_east_to_west" else "flow_west_to_east")
    if read ~= nil and amount_of(read, "polymer_resin", "solid") >= PELLET_MOL then
        add("pellets_waiting")
    end
    return { lines = lines }
end

return pyrolyzer
