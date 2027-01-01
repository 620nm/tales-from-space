-- Radiological decontamination runtime: wall-mounted decontamination shower
-- spray cycles (clean water washing into floor drains vs contaminated supply
-- depositing onto bathers) and wet-mop surface-film wiping into vessels.
--
-- Pure at module load (no top-level `sim.*` calls) so vessel declarations can
-- require this library while `sim == nil`; `decon.register()` binds messages,
-- timer, and `shower` behavior from `content/main.luau`.

local shower_control = require("@lib/radiation/shower_control")

local decon = {}

type MessageArgs = { [string]: string | number | boolean | Quantity }

type FeedSurvey = {
    liquid_moles: number,
    liquid_l: number,
    condensed_moles: number,
    has_radio: boolean,
    condensed_radio: { [string]: number },
    gas_radio: { [string]: number },
}

-- Prototype, timer, and cycle cadence (1.0 s spray interval).
decon.SHOWER_PROTOTYPE = "shower"
decon.SHOWER_CYCLE_TIMER = "lunatic/tfs:shower_cycle"
decon.SHOWER_CYCLE_SECONDS = 1.0

-- Metered spray floor-drain flush capacity (0.5 L/s ~= 27.75 mol/s water)
-- and absolute-zero offset for Celsius heater setpoints.
decon.SHOWER_DRAIN_FLUSH_MOL = 15.0
local ABSOLUTE_ZERO_C = 273.15
local SECONDS_PER_MINUTE = 60.0

-- Fraction of sprayed radioisotopes deposited onto bathers when feed water is
-- contaminated; conserved out of the sprayed tile cell.
decon.CONTAMINATED_SPRAY_SHARE = 0.25

-- Wet-mop surface-film wash fractions (`space_cleaner` beats plain `water`).
decon.MOP_WATER_WASH_FRACTION = 0.80
decon.MOP_CLEANER_WASH_FRACTION = 0.95
decon.MOP_LIQUID_MIN_MOL = 1e-6

local LIQUID_EPSILON_MOL = 1e-4
local FILM_EPSILON_MOL = 1e-9
local MOP_MIN_HEADSPACE_L = 1e-4
local FLOOR_DRAIN_PROTOTYPE = "floor_drain"

-- The host accepts 4,096 effects and 1 MiB per occurrence. A film effect
-- with all seven isotope names fits in 512 bytes. Reserve 16 such slots
-- for the timer, water, sound, gas draws, valve wash and drain.
local MAX_SPRAY_TARGETS = (1024 * 1024) // 512 - 16
-- Leave four times the census work for the film calls and their arguments.
local SPRAY_RESERVE = 0.8
local DRAIN_RESERVE = 0.1

local MSG_PREFIX = "lunatic/tfs:lib.radiation.decon."
local MSG_SHOWER_ON = MSG_PREFIX .. "shower_on"
local MSG_SHOWER_OFF = MSG_PREFIX .. "shower_off"
local MSG_SHOWER_DRY = MSG_PREFIX .. "shower_dry"
local MSG_SHOWER_EXAMINE_OFF = MSG_PREFIX .. "shower_examine_off"
local MSG_SHOWER_EXAMINE_ON = MSG_PREFIX .. "shower_examine_on"
local MSG_SHOWER_EXAMINE_ON_DRY = MSG_PREFIX .. "shower_examine_on_dry"
local MSG_MOP_WASHED = MSG_PREFIX .. "mop_washed"
local MSG_MOP_FULL = MSG_PREFIX .. "mop_full"

local ZERO_PLACEHOLDER_MESSAGES: { string } = table.freeze({
    MSG_SHOWER_ON,
    MSG_SHOWER_OFF,
    MSG_SHOWER_DRY,
    MSG_SHOWER_EXAMINE_OFF,
    MSG_SHOWER_EXAMINE_ON,
    MSG_SHOWER_EXAMINE_ON_DRY,
    MSG_MOP_FULL,
    shower_control.MANUAL_ONLY_KEY,
})

local radioactive_table: { [string]: boolean } = {
    radium = true,
    radon = true,
    polonium = true,
    uranium = true,
    uf6 = true,
    tritium = true,
    tritiated_water = true,
}
local RADIOACTIVE_SUBSTANCES: { [string]: boolean } = table.freeze(radioactive_table)

local registered = false

local function send_msg(recipient: Handle, key: string, args: MessageArgs): ()
    sim.message.send({
        recipient = recipient,
        message = sim.msg(key, args),
    })
end

local function entity_label(target: Handle): string
    return target.name or target.prototype or target.base or "?"
end

local function schedule_shower_cycle(shower: Handle): ()
    sim.timer.schedule({
        id = decon.SHOWER_CYCLE_TIMER,
        scope = shower,
        delay_seconds = decon.SHOWER_CYCLE_SECONDS,
        payload = nil,
    })
end

local function survey_feed(reading: MatterRead?): FeedSurvey
    local liquid_moles = 0.0
    local liquid_ml = 0.0
    local condensed_moles = 0.0
    local has_radio = false
    local condensed_radio: { [string]: number } = {}
    local gas_radio: { [string]: number } = {}
    if reading == nil then
        return {
            liquid_moles = 0.0,
            liquid_l = 0.0,
            condensed_moles = 0.0,
            has_radio = false,
            condensed_radio = condensed_radio,
            gas_radio = gas_radio,
        }
    end
    for substance, entry in reading.contents do
        local liq = entry.liquid or 0.0
        local sol = entry.solid or 0.0
        local gas = entry.gas or 0.0
        local cond = liq + sol
        liquid_moles += liq
        liquid_ml += entry.liquid_ml or 0.0
        condensed_moles += cond
        if RADIOACTIVE_SUBSTANCES[substance] == true then
            if cond > FILM_EPSILON_MOL then
                has_radio = true
                condensed_radio[substance] = cond
            elseif gas > FILM_EPSILON_MOL then
                has_radio = true
                gas_radio[substance] = gas
            end
        end
    end
    return {
        liquid_moles = liquid_moles,
        liquid_l = liquid_ml / 1000.0,
        condensed_moles = condensed_moles,
        has_radio = has_radio,
        condensed_radio = condensed_radio,
        gas_radio = gas_radio,
    }
end

local function read_shower_port(shower: Handle): (MatterOwner?, MatterRead?)
    local port = shower:matter_port("back")
    if port == nil then
        return nil, nil
    end
    return port, sim.matter_read(port)
end

local function append_carried_gear(body: Handle, out: { Handle }, skip: Handle?): ()
    -- Non-nested inventory is bounded by the hand and equipment slots.
    local rows = sim.inventory(body, { nested = false })
    for i = 1, #rows do
        local item = rows[i].item
        if item.alive and item ~= skip then
            out[#out + 1] = item
        end
    end
end

-- A bather's gear enters once, through inventory. Dirty feed splits its
-- deposit across the entire group, so never spray from a partial census.
local function collect_spray_targets(at: TileAddress, contaminated: boolean): { Handle }?
    local page = sim.query.things({
        center = at,
        shape = { circle = { radius = 0 } },
        filter = { placement = "placed", kind = if contaminated then "body" else nil },
    })
    if page.cut_short or page.next_cursor ~= nil or sim.headroom() < SPRAY_RESERVE then
        return nil
    end
    local targets: { Handle } = {}
    for _, ent in page.rows do
        local kind = if contaminated then "body" else ent.kind
        if kind == "body" then
            targets[#targets + 1] = ent
            append_carried_gear(ent, targets, nil)
        elseif kind == "item" then
            targets[#targets + 1] = ent
        end
        -- Gear can put even a short page over budget. Defer the whole spray
        -- before drawing water so the already scheduled cycle can try again.
        if #targets > MAX_SPRAY_TARGETS or sim.headroom() < SPRAY_RESERVE then
            return nil
        end
    end
    return targets
end

-- Same-tile drains precede all neighbors. Skip any without a working port.
local function find_nearby_drain_port(at: TileAddress): MatterOwner?
    local page = sim.query.things({
        center = at,
        shape = { circle = { radius = 1 } },
        filter = { prototype = FLOOR_DRAIN_PROTOTYPE, placement = "placed" },
        order = "distance",
    })
    if page.cut_short or page.next_cursor ~= nil then
        return nil
    end
    for _, drain in page.rows do
        if sim.headroom() < DRAIN_RESERVE then
            return nil
        end
        local port = drain:matter_port("back")
        if port ~= nil then
            return port
        end
    end
    return nil
end

local function spray_contaminated(
    port: MatterOwner,
    at: TileAddress,
    feed: FeedSurvey,
    spray_amount: number,
    bathers: { Handle }
): ()
    local spray_ratio = if feed.condensed_moles > 0.0
        then spray_amount / feed.condensed_moles
        else 0.0
    local sprayed_radio: { [string]: number } = {}
    for substance, moles in feed.condensed_radio do
        local sprayed = moles * spray_ratio
        if sprayed > FILM_EPSILON_MOL then
            sprayed_radio[substance] = sprayed
        end
    end
    for substance, moles in feed.gas_radio do
        local take = moles * spray_ratio
        if take > FILM_EPSILON_MOL then
            local gas_refused = sim.matter.transfer({
                from = port,
                to = at.matter,
                amount = take,
                phases = { "gas" },
                substance = substance,
                reason = "shower",
            })
            if gas_refused == nil then
                sprayed_radio[substance] = take
            end
        end
    end

    if #bathers == 0 then
        return
    end
    local deposit_map: { [string]: number } = {}
    local any_deposit = false
    for substance, sprayed in sprayed_radio do
        local share = (sprayed * decon.CONTAMINATED_SPRAY_SHARE) / #bathers
        if share > FILM_EPSILON_MOL then
            deposit_map[substance] = share
            any_deposit = true
        end
    end
    if not any_deposit then
        return
    end
    for _, target in bathers do
        sim.film.deposit(target, deposit_map, { from = at })
    end
end

local function wash_clean_targets(shower: Handle, at: TileAddress, targets: { Handle }): ()
    -- Rinse the valve too so shutting it off cannot re-contaminate a bather.
    targets[#targets + 1] = shower
    for _, target in targets do
        local film = sim.film.read(target)
        if film ~= nil and film.moles > FILM_EPSILON_MOL then
            sim.film.wash(target, nil, { into = at })
        end
    end
end

local function flush_runoff_to_drain(at: TileAddress): ()
    if sim.matter.liquid_settling(at) ~= "settled" then
        return
    end
    local drain_port = find_nearby_drain_port(at)
    if drain_port == nil then
        return
    end
    sim.matter.transfer({
        from = at.matter,
        to = drain_port,
        amount = decon.SHOWER_DRAIN_FLUSH_MOL,
        phases = { "solid", "liquid" },
        reason = "drain",
    })
end

local function mop_fraction_from_read(mop_read: MatterRead?): number?
    if mop_read == nil then
        return nil
    end
    local cleaner = mop_read.contents.space_cleaner
    if cleaner ~= nil and (cleaner.liquid or 0.0) > decon.MOP_LIQUID_MIN_MOL then
        return decon.MOP_CLEANER_WASH_FRACTION
    end
    local water = mop_read.contents.water
    if water ~= nil and (water.liquid or 0.0) > decon.MOP_LIQUID_MIN_MOL then
        return decon.MOP_WATER_WASH_FRACTION
    end
    return nil
end

function decon.is_radioactive(substance: string): boolean
    return RADIOACTIVE_SUBSTANCES[substance] == true
end

function decon.mop_wash_fraction(mop: Handle): number?
    if not mop.alive then
        return nil
    end
    return mop_fraction_from_read(sim.matter_read(mop))
end

-- Wash surface-film contamination off `target` (and worn/held gear on a body)
-- into a wetted mop, conserving every mole. Returns true when handled.
function decon.try_mop_wash(
    actor: Handle,
    mop: Handle,
    target: Handle,
    at: TileAddress
): boolean
    if not mop.alive or not target.alive or target == mop then
        return false
    end
    local mop_read = sim.matter_read(mop)
    local fraction = mop_fraction_from_read(mop_read)
    if fraction == nil or mop_read == nil then
        return false
    end

    local dirty: { Handle } = {}
    local root_film = sim.film.read(target)
    if root_film ~= nil and root_film.moles > FILM_EPSILON_MOL then
        dirty[#dirty + 1] = target
    end
    if target.kind == "body" then
        local gear: { Handle } = {}
        append_carried_gear(target, gear, mop)
        for i = 1, #gear do
            local item = gear[i]
            local item_film = sim.film.read(item)
            if item_film ~= nil and item_film.moles > FILM_EPSILON_MOL then
                dirty[#dirty + 1] = item
            end
        end
    end
    if #dirty == 0 then
        return false
    end

    if mop_read.headspace_l <= MOP_MIN_HEADSPACE_L then
        send_msg(actor, MSG_MOP_FULL, {})
        return true
    end

    local washed_any = false
    for i = 1, #dirty do
        local refusal = sim.film.wash(dirty[i], fraction, { into = mop })
        if refusal == nil then
            washed_any = true
        end
    end
    if not washed_any then
        return false
    end
    sim.sound.play({ sound = "slosh", at = at })
    send_msg(actor, MSG_MOP_WASHED, { subject = entity_label(target) })
    return true
end

function decon.on_shower_use(ev: InteractionUsePayload): boolean | { replaced: boolean } | { refused: string }
    local held = ev.implement
    local wrench_use = held ~= nil and held.prototype == "wrench"
    if ev.gesture ~= "primary" or (held ~= nil and not wrench_use) then
        return { replaced = false }
    end
    local shower = ev.subject
    local user = ev.actor
    if not shower_control.can_manually_operate(user, shower) then
        return { refused = shower_control.MANUAL_ONLY_KEY }
    end
    local _, reading = read_shower_port(shower)
    if wrench_use then
        shower_control.open_panel(user, shower, reading)
        return true
    end
    if shower.state == "on" then
        sim.timer.cancel({ scope = shower, id = decon.SHOWER_CYCLE_TIMER })
        sim.appearance.set_state({ entity = shower, state = "off" })
        shower_control.set_water_overlay(shower, false)
        shower_control.set_draw_w(shower, 0.0)
        sim.sound.play({ sound = "shower_end", at = ev.at })
        send_msg(user, MSG_SHOWER_OFF, {})
        shower_control.refresh_ui(shower, reading)
        return true
    end

    sim.appearance.set_state({ entity = shower, state = "on" })
    sim.sound.play({ sound = "shower_start", at = ev.at })
    local feed = survey_feed(reading)
    local config = shower_control.read_config(shower)
    local wet = feed.liquid_moles > LIQUID_EPSILON_MOL
    shower_control.set_water_overlay(shower, wet and config.flow_lpm > 0)
    send_msg(user, if wet then MSG_SHOWER_ON else MSG_SHOWER_DRY, {})
    schedule_shower_cycle(shower)
    shower_control.refresh_ui(shower, reading)
    return true
end

function decon.on_shower_initialize(ev: EntityInitializeDonePayload): ()
    local shower = ev.entity
    if shower.alive and shower.state == "on" then
        local _, reading = read_shower_port(shower)
        local feed = survey_feed(reading)
        local config = shower_control.read_config(shower)
        shower_control.set_water_overlay(shower, feed.liquid_moles > LIQUID_EPSILON_MOL and config.flow_lpm > 0)
        schedule_shower_cycle(shower)
    end
end

function decon.on_shower_cycle(ev: TimerFirePayload): ()
    local shower = ev.scope_entity
    if shower == nil or not shower.alive or shower.state ~= "on" then
        return
    end
    schedule_shower_cycle(shower)

    local at = shower.tile
    if at == nil then
        return
    end
    local config = shower_control.read_config(shower)
    local port, reading = read_shower_port(shower)
    if port == nil or reading == nil then
        shower_control.set_water_overlay(shower, false)
        shower_control.set_draw_w(shower, 0.0)
        shower_control.refresh_ui(shower, nil)
        return
    end
    local feed = survey_feed(reading)
    if config.flow_lpm <= 0 or feed.liquid_l <= 1e-9 or feed.liquid_moles <= LIQUID_EPSILON_MOL then
        shower_control.set_water_overlay(shower, false)
        shower_control.set_draw_w(shower, 0.0)
        shower_control.refresh_ui(shower, reading)
        return
    end

    local target_l = (config.flow_lpm / SECONDS_PER_MINUTE) * decon.SHOWER_CYCLE_SECONDS
    local share = if target_l >= feed.liquid_l then 1.0 else (target_l / feed.liquid_l)
    local spray_amount = share * feed.condensed_moles
    if spray_amount <= LIQUID_EPSILON_MOL then
        shower_control.set_water_overlay(shower, false)
        shower_control.set_draw_w(shower, 0.0)
        shower_control.refresh_ui(shower, reading)
        return
    end
    local targets = collect_spray_targets(at, feed.has_radio)
    if targets == nil then
        shower_control.set_water_overlay(shower, false)
        shower_control.set_draw_w(shower, 0.0)
        shower_control.refresh_ui(shower, reading)
        return
    end

    local powered = sim.is_powered(shower)
    local setpoint_k = config.temp_c + ABSOLUTE_ZERO_C
    local cond_c = reading.heat_capacity_j_per_k - reading.gas_heat_capacity_j_per_k
    if cond_c < 0.0 then
        cond_c = 0.0
    end
    local parcel_c = cond_c * share
    local delta_k = setpoint_k - reading.temp_k
    local heat_j = if config.heater_on and powered and delta_k > 0.0 and parcel_c > 0.0
        then parcel_c * delta_k
        else 0.0
    local needed_w = heat_j / decon.SHOWER_CYCLE_SECONDS
    local refused = sim.matter.transfer({
        from = port,
        to = at.matter,
        amount = spray_amount,
        phases = { "liquid", "solid" },
        reason = "shower",
    })
    if refused ~= nil then
        shower_control.set_water_overlay(shower, false)
        shower_control.set_draw_w(shower, 0.0)
        shower_control.refresh_ui(shower, reading)
        return
    end

    shower_control.set_water_overlay(shower, true)
    sim.sound.play({ sound = "shower_loop", at = at })
    if heat_j > 0.0 then
        sim.matter.add_energy({ owner = at.matter, joules = heat_j })
        shower_control.set_draw_w(shower, needed_w)
    else
        shower_control.set_draw_w(shower, 0.0)
    end
    if feed.has_radio then
        spray_contaminated(port, at, feed, spray_amount, targets)
    else
        wash_clean_targets(shower, at, targets)
        flush_runoff_to_drain(at)
    end
    local _, after = read_shower_port(shower)
    shower_control.refresh_ui(shower, after)
end

function decon.on_shower_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local shower = ev.subject
    if shower == nil or not shower.alive then
        return { lines = lines }
    end
    if shower.state ~= "on" then
        lines[#lines + 1] = {
            key = "shower_status",
            message = sim.msg(MSG_SHOWER_EXAMINE_OFF, {}),
        }
        return { lines = lines }
    end
    local _, reading = read_shower_port(shower)
    local feed = survey_feed(reading)
    local key = if feed.liquid_moles > LIQUID_EPSILON_MOL
        then MSG_SHOWER_EXAMINE_ON
        else MSG_SHOWER_EXAMINE_ON_DRY
    lines[#lines + 1] = {
        key = "shower_status",
        message = sim.msg(key, {}),
    }
    return { lines = lines }
end

-- Scope passive floor pickup (`from == nil`) to tiles holding radioactive
-- condensed/suspended matter so clean pools (lube, sea water) and cryogenic
-- frost (HCN) are never tracked off the floor; shedding and entity touch
-- pass through untouched.
local function veto_non_radioactive_pickup(ev: FilmTransferPayload): { canceled: boolean }
    if ev.from ~= nil or ev.to == nil then
        return { canceled = false }
    end
    local reading = sim.matter_read(ev.at.matter)
    if reading == nil then
        return { canceled = true }
    end
    for substance, entry in reading.contents do
        if RADIOACTIVE_SUBSTANCES[substance] == true then
            local condensed = (entry.solid or 0.0)
                + (entry.liquid or 0.0)
                + (entry.suspended or 0.0)
            if condensed > FILM_EPSILON_MOL then
                return { canceled = false }
            end
        end
    end
    return { canceled = true }
end

-- Register decontamination messages, entity-scoped shower cycle timer, and the
-- `shower` behavior (called from `content/main.luau` because
-- `content/structures/` files do not run in the script VM).
function decon.register(): ()
    if registered then
        return
    end
    registered = true

    for _, key in ZERO_PLACEHOLDER_MESSAGES do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("message", MSG_MOP_WASHED, { placeholders = { "subject" } })
    shower_control.register_fields()

    local cycle_timer = sim.define("timer", decon.SHOWER_CYCLE_TIMER, { scope = "entity" })
    cycle_timer:handle("timer.fire", { kind = "react" }, decon.on_shower_cycle)

    local behavior = sim.define("behavior", "lunatic/tfs:" .. decon.SHOWER_PROTOTYPE, {
        prototype = decon.SHOWER_PROTOTYPE,
    })
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, decon.on_shower_use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, shower_control.on_act)
    behavior:handle("flow.source.done", { kind = "react" }, shower_control.on_flow_source)
    behavior:handle("entity.initialize.done", { kind = "react" }, decon.on_shower_initialize)
    behavior:handle("examine.lines", { kind = "transform" }, decon.on_shower_examine)
    sim.handle("film.transfer", { kind = "veto" }, veto_non_radioactive_pickup)
end

return decon
