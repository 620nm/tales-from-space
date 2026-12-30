-- Breathing, internals, and gas inhalation (tg _lungs.dm, tanks.dm, life.dm).
--
-- Drives each animate human body's lungs on an 8 s entity timer via
-- `sim.bellows.stroke`, judges inhaled partial pressures against tg thresholds,
-- absorbs inhalable vapors into circulation via selective `sim.matter.transfer`,
-- and manages portable tank internals + the `supply_kpa` HUD property.
local breathing = {}

-- tg SSmobs (2 s) x next_breath (4) = 8 s (carbon/life.dm:46-57).
local BREATH_PERIOD_SECONDS = 8
-- tg BREATH_VOLUME 1.99 L (code/__DEFINES/atmospherics/atmos_mob_interaction.dm:10).
local BREATH_VOLUME_M3 = 1.99 / 1000.0
local R_GAS = 8.314462618
local PP_SLACK = 1e-6

-- tg lung thresholds and TfS calibrated low-pressure / recovery values:
-- safe_oxygen_min 16 kPa, safe_co2_max 10 kPa, safe_plasma_max 0.05 kPa
-- (_lungs.dm:47,50,53); SUFFOCATION_OXYLOSS 3 (mobs.dm:247); CO2 marks 12/30 s
-- costing 3/8 (_lungs.dm:330-338); HAZARD_LOW_PRESSURE 20 kPa
-- (atmos_mob_interaction.dm:45); plasma x10 clamped 1..10 (_lungs.dm:380;
-- atmos_mob_interaction.dm:31-32).
local BREATHABLE_MIN_KPA = 16.0
local SUFFOCATION_DAMAGE = 3.0
local BREATH_HEAL = 5.0
local LOW_PRESSURE_BELOW_KPA = 20.0
local LOW_PRESSURE_DAMAGE = 20.0
local WASTE_MAX_KPA = 10.0
local WASTE_OVERLOAD_SECS = 12.0
local WASTE_LETHAL_SECS = 30.0
local WASTE_OVERLOAD_DAMAGE = 3.0
local WASTE_LETHAL_DAMAGE = 8.0
local TOXIC_MAX_KPA = 0.05
local TOXIC_DAMAGE_SCALE = 10.0
local TOXIC_DAMAGE_MIN = 1.0
local TOXIC_DAMAGE_MAX = 10.0
local INHALE_EPSILON = 1e-12

local ROUND_FLAG_KEY = "lunatic/tfs:breathing"
local BREATH_TIMER_ID = "lunatic/tfs:breathing"
local WASTE_OVERLOAD_FIELD = "lunatic/tfs:waste_overload_since"
local SUPPLY_PROPERTY = "supply_kpa"

local BREATHABLE: { [string]: boolean } = { o2 = true }
local WASTE: { [string]: boolean } = { co2 = true }
local TOXIC: { [string]: boolean } = { plasma = true }
type InhaleRule = { id: string, fraction: number }

-- Inhalable gases and vapors absorbed from lungs into circulation
-- (`docs/RADIATION.md` documents the tuned radioactive gas uptake fractions).
local INHALE_RULES: { InhaleRule } = {
    { id = "ammonia", fraction = 0.5 },
    { id = "chlorine", fraction = 0.9 },
    { id = "hcn", fraction = 0.9 },
    { id = "tritium", fraction = 0.5 },
    { id = "radon", fraction = 0.5 },
    { id = "tritiated_water", fraction = 0.9 },
}
local MASK_PROTOS: { [string]: boolean } = { breath_mask = true }
local INTERNALS_HELMET_PROTOS: { [string]: boolean } = { hea_helmet = true }
-- What keeps a vacuum off the skin: a suit sealed by itself, or one sealed
-- only while the headwear slot holds the helmet it names.
local PRESSURE_PROOF_PROTOS: { [string]: boolean } = { eva_suit = true }
local PRESSURE_PROOF_WITH_HELMET: { [string]: string } = { hea_suit = "hea_helmet" }
local TANK_PROTOS: { [string]: boolean } = {
    emergency_tank = true,
    oxygen_tank = true,
}

local MSG_NO_APPARATUS = "lunatic/tfs:lib.breathing.no_apparatus"
local MSG_NOT_CARRIED = "lunatic/tfs:lib.breathing.not_carried"
local MSG_SUPPLY_LOST = "lunatic/tfs:lib.breathing.supply_lost"
local MSG_VALVE_OPEN = "lunatic/tfs:lib.breathing.valve_open"
local MSG_VALVE_SHUT = "lunatic/tfs:lib.breathing.valve_shut"

local LEDGER_INHALED = "lunatic/tfs:inhaled"
local LEDGER_INTERNALS_OPENED = "lunatic/tfs:internals_opened"
local LEDGER_INTERNALS_CLOSED = "lunatic/tfs:internals_closed"

type SupplyEntry = {
    body_ref: EntityRef,
    tank_ref: EntityRef,
    tank_key: string,
}

type PendingStroke = {
    body_ref: EntityRef,
    lungs_ref: EntityRef,
    tank_ref: EntityRef?,
    lungs_cap: number,
    ambient_kpa: number,
    pressure_proof: boolean,
    src_temp_k: number,
    src_airborne: number,
    src_gas: { [string]: number },
}

export type InternalsReadout = {
    connected: boolean,
    pressure_kpa: number?,
}

local supply_by_body: { [string]: SupplyEntry } = {}
local body_by_tank: { [string]: string } = {}
local pending_strokes: { [number]: PendingStroke } = {}
local inhaled_seen: { [string]: boolean } = {}
local next_stroke_token = 0
local supply_listeners: { (body: Handle, tank: Handle, connected: boolean) -> () } = {}
local internals_listeners: { (body: Handle) -> () } = {}
local registered = false

local function entity_key(entity: Handle): string
    return tostring(entity)
end

local function matches_proto(item: Handle, set: { [string]: boolean }): boolean
    local proto = item.prototype
    if proto ~= nil and set[proto] == true then
        return true
    end
    local base = item.base
    return base ~= nil and set[base] == true
end

local function breathing_enabled(): boolean
    local flag = sim.round.flag(ROUND_FLAG_KEY)
    return flag ~= false
end

local function inventory_direct(body: Handle): { InventoryItem }
    return sim.inventory(body, { nested = false })
end

local function wears_mask_in(rows: { InventoryItem }): boolean
    for i = 1, #rows do
        local row = rows[i]
        if row.location.kind == "worn"
            and row.location.equipment_slot == "mask"
            and matches_proto(row.item, MASK_PROTOS)
        then
            return true
        end
    end
    return false
end

local function worn_in(rows: { InventoryItem }, slot: string): Handle?
    -- By index: `sim.inventory` keeps `active_hand` beside its rows.
    for i = 1, #rows do
        local row = rows[i]
        if row.location.kind == "worn" and row.location.equipment_slot == slot then
            return row.item
        end
    end
    return nil
end

local function worn_internals_helmet_in(rows: { InventoryItem }): Handle?
    local helmet = worn_in(rows, "headwear")
    if helmet ~= nil and matches_proto(helmet, INTERNALS_HELMET_PROTOS) then
        return helmet
    end
    return nil
end

local function has_internals_apparatus_in(rows: { InventoryItem }): boolean
    return wears_mask_in(rows) or worn_internals_helmet_in(rows) ~= nil
end

local function wears_pressure_proof_in(rows: { InventoryItem }): boolean
    local suit = worn_in(rows, "suit")
    if suit == nil then
        return false
    end
    if matches_proto(suit, PRESSURE_PROOF_PROTOS) then
        return true
    end
    local wanted = PRESSURE_PROOF_WITH_HELMET[suit.prototype or ""]
    local helmet = if wanted ~= nil then worn_in(rows, "headwear") else nil
    return helmet ~= nil and helmet.prototype == wanted
end

local function wears_pressure_proof(body: Handle): boolean
    return wears_pressure_proof_in(inventory_direct(body))
end

local function directly_carried_in(rows: { InventoryItem }, item: Handle): boolean
    for i = 1, #rows do
        local row = rows[i]
        if (row.location.kind == "hand" or row.location.kind == "worn") and row.item == item then
            return true
        end
    end
    return false
end

local HELD_TANK_LIVE = {
    "matter.holder",
    "tank.release_kpa",
}
local HELD_TANK_ACTIONS: { [string]: number } = {
    release_kpa = 16,
}

local function tank_view(connected: boolean): JsonObjectInput
    return {
        kind = "held_tank",
        internals = connected,
    }
end

local function update_tank_window(body: Handle, tank: Handle, connected: boolean): ()
    if body.alive and tank.alive then
        ui.update({
            viewer = body,
            owner = tank,
            view = tank_view(connected),
            actions = HELD_TANK_ACTIONS,
            live = { keys = HELD_TANK_LIVE },
        })
    end
end

local function notify_supply_listeners(body: Handle, tank: Handle?, connected: boolean): ()
    if not body.alive or tank == nil or not tank.alive then
        return
    end
    for i = 1, #supply_listeners do
        supply_listeners[i](body, tank, connected)
    end
end

local function notify_internals_listeners(body: Handle): ()
    if not body.alive then
        return
    end
    for i = 1, #internals_listeners do
        internals_listeners[i](body)
    end
end

local function write_supply_kpa(body: Handle, value: number?): ()
    if body.alive then
        sim.body.set_property({
            entity = body,
            property = SUPPLY_PROPERTY,
            value = value,
        })
    end
end

local function clear_supply(
    body_key: string,
    entry: SupplyEntry,
    forced: boolean,
    notify_user: boolean
): ()
    supply_by_body[body_key] = nil
    if body_by_tank[entry.tank_key] == body_key then
        body_by_tank[entry.tank_key] = nil
    end
    local body = sim.resolve(entry.body_ref)
    local tank = sim.resolve(entry.tank_ref)
    if body ~= nil and body.alive then
        write_supply_kpa(body, nil)
        sim.ledger.record({
            kind = LEDGER_INTERNALS_CLOSED,
            fields = { target = body, forced = forced },
        })
        if notify_user then
            if forced then
                sim.message.send({
                    recipient = body,
                    message = sim.msg(MSG_SUPPLY_LOST, {}),
                })
            else
                local tank_name = (if tank ~= nil then tank.name else nil) or "tank"
                sim.message.send({
                    recipient = body,
                    message = sim.msg(MSG_VALVE_SHUT, { tank = tank_name }),
                })
            end
        end
        -- A tank that left the body took its window and buttons with it, and
        -- the dead have none.
        local now = sim.body.read(body)
        local carried = tank ~= nil and tank.alive and directly_carried_in(inventory_direct(body), tank)
        if tank ~= nil and carried and now ~= nil and now.controllable then
            update_tank_window(body, tank, false)
            notify_supply_listeners(body, tank, false)
        end
        notify_internals_listeners(body)
    end
end

local function revalidate_entry(
    body_key: string,
    entry: SupplyEntry,
    inventory: { InventoryItem }?,
    observed_body: Handle?,
    body_facts: BodyRead?
): Handle?
    local body = sim.resolve(entry.body_ref)
    local tank = sim.resolve(entry.tank_ref)
    if body == nil or not body.alive or tank == nil or not tank.alive then
        clear_supply(body_key, entry, true, body ~= nil and body.alive)
        return nil
    end
    local observations_match = observed_body ~= nil and observed_body == body
    local snapshot = if observations_match and body_facts ~= nil then body_facts else sim.body.read(body)
    if snapshot == nil or not snapshot.animate then
        clear_supply(body_key, entry, true, false)
        return nil
    end
    local rows = if observations_match and inventory ~= nil then inventory else inventory_direct(body)
    if not directly_carried_in(rows, tank) or not has_internals_apparatus_in(rows) then
        clear_supply(body_key, entry, true, true)
        return nil
    end
    return tank
end

local function revalidate_body(
    body: Handle,
    inventory: { InventoryItem }?,
    body_facts: BodyRead?
): Handle?
    local bkey = entity_key(body)
    local entry = supply_by_body[bkey]
    if entry == nil then
        return nil
    end
    return revalidate_entry(bkey, entry, inventory, body, body_facts)
end

local function revalidate_all_supplies(): ()
    local keys: { string } = {}
    for bkey in supply_by_body do
        keys[#keys + 1] = bkey
    end
    table.sort(keys)
    for _, bkey in keys do
        local entry = supply_by_body[bkey]
        if entry ~= nil then
            revalidate_entry(bkey, entry, nil)
        end
    end
end

function breathing.add_supply_listener(
    fn: (body: Handle, tank: Handle, connected: boolean) -> ()
): ()
    supply_listeners[#supply_listeners + 1] = fn
end

function breathing.add_internals_listener(fn: (body: Handle) -> ()): ()
    internals_listeners[#internals_listeners + 1] = fn
end

function breathing.internals_readout(body: Handle): InternalsReadout
    local tank = revalidate_body(body, nil)
    if tank == nil then
        return { connected = false }
    end
    local tank_read = sim.matter_read(tank)
    return {
        connected = true,
        pressure_kpa = if tank_read ~= nil then tank_read.pressure_kpa else 0.0,
    }
end

local function is_supply(body: Handle, tank: Handle): boolean
    local bkey = entity_key(body)
    local entry = supply_by_body[bkey]
    if entry == nil then
        return false
    end
    local resolved = sim.resolve(entry.tank_ref)
    return resolved ~= nil and resolved == tank
end
breathing.is_supply = is_supply

function breathing.is_using_internals(body: Handle): boolean
    return revalidate_body(body, nil) ~= nil
end

-- Read protection before supply loss can refresh actions. The projection is
-- a pure read of this body's direct inventory within the same handler.
function breathing.read_protection<T>(
    body: Handle,
    project: ({ InventoryItem }) -> T
): (T, boolean)
    local rows = inventory_direct(body)
    local protection = project(rows)
    return protection, revalidate_body(body, rows) ~= nil
end

function breathing.tank_view(body: Handle, tank: Handle): JsonObjectInput
    return tank_view(is_supply(body, tank))
end

local function open_tank_window(body: Handle, tank: Handle): ()
    ui.open({
        viewer = body,
        owner = tank,
        view = tank_view(is_supply(body, tank)),
        actions = HELD_TANK_ACTIONS,
        live = { keys = HELD_TANK_LIVE },
    })
end
breathing.open_tank_window = open_tank_window

function breathing.handle_tank_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.action ~= "release_kpa" then
        return { replaced = false }
    end
    local now = sim.property.read(ev.subject)
    if now == nil then
        return true
    end
    local row = now["tank.release_kpa"] :: { value: number, min: number?, max: number? }?
    if row == nil then
        return true
    end
    local typed = if type(ev.value) == "string" then tonumber(ev.value) else nil
    if typed == nil or typed ~= typed or typed == math.huge or typed == -math.huge then
        return true
    end
    local clamped = typed
    if row.min ~= nil and clamped < row.min then
        clamped = row.min
    end
    if row.max ~= nil and clamped > row.max then
        clamped = row.max
    end
    sim.property.set({
        subject = ev.subject,
        values = { ["tank.release_kpa"] = clamped },
    })
    return true
end

function breathing.toggle_internals(body: Handle, tank: Handle): boolean
    if not body.alive or not tank.alive then
        return true
    end
    local snapshot = sim.body.read(body)
    if snapshot == nil or not snapshot.animate then
        return true
    end
    local bkey = entity_key(body)
    local current = supply_by_body[bkey]
    if current ~= nil then
        local current_tank = sim.resolve(current.tank_ref)
        if current_tank ~= nil and current_tank == tank then
            clear_supply(bkey, current, false, true)
            open_tank_window(body, tank)
            return true
        end
    end
    if not matches_proto(tank, TANK_PROTOS) then
        return true
    end
    local rows = inventory_direct(body)
    if not directly_carried_in(rows, tank) then
        sim.message.send({
            recipient = body,
            message = sim.msg(MSG_NOT_CARRIED, {}),
        })
        open_tank_window(body, tank)
        return true
    end
    if not has_internals_apparatus_in(rows) then
        sim.message.send({
            recipient = body,
            message = sim.msg(MSG_NO_APPARATUS, {}),
        })
        open_tank_window(body, tank)
        return true
    end
    if current ~= nil then
        clear_supply(bkey, current, false, false)
    end
    local tkey = entity_key(tank)
    local prev_owner = body_by_tank[tkey]
    if prev_owner ~= nil and prev_owner ~= bkey then
        local prev_entry = supply_by_body[prev_owner]
        if prev_entry ~= nil then
            clear_supply(prev_owner, prev_entry, true, true)
        end
    end
    supply_by_body[bkey] = {
        body_ref = body:ref(),
        tank_ref = tank:ref(),
        tank_key = tkey,
    }
    body_by_tank[tkey] = bkey
    local tank_read = sim.matter_read(tank)
    write_supply_kpa(body, if tank_read ~= nil then tank_read.pressure_kpa else 0.0)
    sim.ledger.record({
        kind = LEDGER_INTERNALS_OPENED,
        fields = { target = body, tank = tank },
    })
    local tank_name = tank.name or "tank"
    sim.message.send({
        recipient = body,
        message = sim.msg(MSG_VALVE_OPEN, { tank = tank_name }),
    })
    notify_supply_listeners(body, tank, true)
    notify_internals_listeners(body)
    open_tank_window(body, tank)
    return true
end

local function on_body_stopped(body: Handle): ()
    local bkey = entity_key(body)
    local entry = supply_by_body[bkey]
    if entry ~= nil then
        clear_supply(bkey, entry, true, false)
    end
    if sim.field.get(body, WASTE_OVERLOAD_FIELD) ~= nil then
        sim.field.clear({ entity = body, key = WASTE_OVERLOAD_FIELD })
    end
end
breathing.on_body_stopped = on_body_stopped

local function schedule(body: Handle): ()
    if not body.alive then
        return
    end
    sim.timer.schedule({
        id = BREATH_TIMER_ID,
        scope = body,
        delay_seconds = BREATH_PERIOD_SECONDS,
    })
end
breathing.schedule = schedule

local function clear_waste_clock(body: Handle): ()
    if sim.field.get(body, WASTE_OVERLOAD_FIELD) ~= nil then
        sim.field.clear({ entity = body, key = WASTE_OVERLOAD_FIELD })
    end
end
breathing.clear_waste_clock = clear_waste_clock

local function ambient_pressure_kpa(body: Handle): number
    local at = body.tile or body.site
    if at == nil then
        return 0.0
    end
    local read = sim.matter_read(at.matter)
    return if read ~= nil then read.pressure_kpa else 0.0
end

local function apply_missed_breath(body: Handle, ambient_kpa: number): ()
    local oxy_dmg = SUFFOCATION_DAMAGE
    if not wears_pressure_proof(body) and ambient_kpa <= LOW_PRESSURE_BELOW_KPA then
        oxy_dmg += LOW_PRESSURE_DAMAGE
    end
    clear_waste_clock(body)
    sim.damage.apply({
        target = body,
        amounts = { oxy = oxy_dmg },
    })
end

local function snapshot_matter(read: MatterRead?): (number, number, { [string]: number })
    if read == nil then
        return 0.0, 0.0, {}
    end
    local airborne = 0.0
    local gas_map: { [string]: number } = {}
    for id, phases in read.contents do
        local g = phases.gas or 0.0
        local s = phases.suspended or 0.0
        if g > 0.0 then
            gas_map[id] = g
        end
        airborne += g + s
    end
    return read.temp_k, airborne, gas_map
end

-- Whether somebody without a mask or a suit can breathe the air on a tile, by
-- the limits a breath is judged by.
function breathing.is_fit(read: MatterRead?): boolean
    if read == nil or read.pressure_kpa <= LOW_PRESSURE_BELOW_KPA then
        return false
    end
    local _, airborne, gases = snapshot_matter(read)
    local function kpa(ids: { [string]: boolean }): number
        local moles = 0.0
        for id in ids do
            moles += gases[id] or 0.0
        end
        return if airborne > 0.0 then read.pressure_kpa * moles / airborne else 0.0
    end
    return kpa(BREATHABLE) >= BREATHABLE_MIN_KPA and kpa(WASTE) <= WASTE_MAX_KPA and kpa(TOXIC) <= TOXIC_MAX_KPA
end

local GAS_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "gas" }

local function drawn_of(pending: PendingStroke, drawn_mol: number, id: string): number
    if pending.src_airborne <= 0.0 or drawn_mol <= 0.0 then
        return 0.0
    end
    local share = (pending.src_gas[id] or 0.0) / pending.src_airborne
    return drawn_mol * share
end

local function pp_kpa_of(pending: PendingStroke, drawn_mol: number, id: string): number
    local mol = drawn_of(pending, drawn_mol, id)
    if mol <= 0.0 or pending.src_temp_k <= 0.0 then
        return 0.0
    end
    return mol * R_GAS * pending.src_temp_k / BREATH_VOLUME_M3 / 1000.0
end

local function on_timer_fire(ev: TimerFirePayload): ()
    local body = ev.scope_entity
    if body == nil or not body.alive then
        return
    end
    -- Always keep the entity timer armed while the body exists so revival
    -- (staff_restore / defib) resumes breathing without re-spawning.
    schedule(body)

    if not breathing_enabled() then
        return
    end
    local snapshot = sim.body.read(body)
    if snapshot == nil or not snapshot.animate then
        on_body_stopped(body)
        return
    end
    local lungs_cap = sim.capacity(body, "breathing")
    if lungs_cap == nil then
        return
    end
    if lungs_cap <= 0.0 then
        apply_missed_breath(body, ambient_pressure_kpa(body))
        return
    end

    local sockets = sim.sockets(body)
    local lungs_socket = if sockets ~= nil then sockets.lungs else nil
    local lungs_seated = if lungs_socket ~= nil then lungs_socket.seated else false
    if type(lungs_seated) == "boolean" or lungs_seated == nil then
        apply_missed_breath(body, ambient_pressure_kpa(body))
        return
    end
    local lungs: Handle = lungs_seated

    local rows = inventory_direct(body)
    local tank = revalidate_body(body, rows, snapshot)
    local helmet = worn_internals_helmet_in(rows)
    local at = body.tile or body.site
    local ambient_read = if at ~= nil then sim.matter_read(at.matter) else nil
    local ambient_kpa = if ambient_read ~= nil then ambient_read.pressure_kpa else 0.0
    local stroke_from: Handle? = nil
    local stroke_to: Handle? = nil
    local src_read: MatterRead? = ambient_read
    if tank ~= nil then
        stroke_from = tank
        src_read = sim.matter_read(tank)
    elseif helmet ~= nil then
        stroke_from = helmet
        stroke_to = helmet
        src_read = sim.matter_read(helmet)
    end
    local src_temp_k, src_airborne, src_gas = snapshot_matter(src_read)

    next_stroke_token += 1
    local tok = next_stroke_token
    pending_strokes[tok] = {
        body_ref = body:ref(),
        lungs_ref = lungs:ref(),
        tank_ref = if tank ~= nil then tank:ref() else nil,
        lungs_cap = lungs_cap,
        ambient_kpa = ambient_kpa,
        pressure_proof = wears_pressure_proof_in(rows),
        src_temp_k = src_temp_k,
        src_airborne = src_airborne,
        src_gas = src_gas,
    }
    local refused = sim.bellows.stroke({
        vessel = lungs,
        from = stroke_from,
        to = stroke_to,
        scale = lungs_cap,
        token = tok,
    })
    if refused ~= nil then
        pending_strokes[tok] = nil
    end
end

local function on_stroke_done(ev: BellowsStrokeDonePayload): ()
    if type(ev.token) ~= "number" then
        return
    end
    local pending = pending_strokes[ev.token]
    if pending == nil then
        return
    end
    pending_strokes[ev.token] = nil
    if ev.result ~= "done" then
        return
    end

    local body = sim.resolve(pending.body_ref)
    if body == nil or not body.alive then
        return
    end
    local snapshot = sim.body.read(body)
    if snapshot == nil or not snapshot.animate then
        return
    end

    local drawn_mol = ev.drawn_mol
    local scale = pending.lungs_cap

    local breathable_pp = 0.0
    for id in BREATHABLE do
        breathable_pp += pp_kpa_of(pending, drawn_mol, id)
    end
    local oxy_dmg = 0.0
    local oxy_heal = 0.0
    if breathable_pp * scale < BREATHABLE_MIN_KPA * (1.0 - PP_SLACK) then
        oxy_dmg += SUFFOCATION_DAMAGE
    else
        oxy_heal += BREATH_HEAL
    end

    if not pending.pressure_proof and pending.ambient_kpa <= LOW_PRESSURE_BELOW_KPA then
        oxy_dmg += LOW_PRESSURE_DAMAGE
    end

    local waste_pp = 0.0
    for id in WASTE do
        waste_pp += pp_kpa_of(pending, drawn_mol, id)
    end
    if waste_pp > WASTE_MAX_KPA then
        local now_s = sim.seconds(sim.tick())
        local since = sim.field.get(body, WASTE_OVERLOAD_FIELD)
        if type(since) ~= "number" then
            sim.field.set({ entity = body, key = WASTE_OVERLOAD_FIELD, value = now_s })
        else
            local elapsed = now_s - since
            if elapsed > WASTE_OVERLOAD_SECS then
                oxy_dmg += WASTE_OVERLOAD_DAMAGE
            end
            if elapsed > WASTE_LETHAL_SECS then
                oxy_dmg += WASTE_LETHAL_DAMAGE
            end
        end
    else
        clear_waste_clock(body)
    end

    local toxic_pp = 0.0
    local toxic_mol = 0.0
    for id in TOXIC do
        toxic_pp += pp_kpa_of(pending, drawn_mol, id)
        toxic_mol += drawn_of(pending, drawn_mol, id)
    end
    local tox_dmg = 0.0
    if toxic_pp > TOXIC_MAX_KPA then
        -- tg `_lungs.dm:380`: `(breath.moles[/datum/gas/plasma] / safe_plasma_max) * 10`,
        -- dividing inhaled moles by `safe_plasma_max` (0.05 kPa) before clamping 1..10.
        local raw = (toxic_mol / TOXIC_MAX_KPA) * TOXIC_DAMAGE_SCALE
        tox_dmg += if raw < TOXIC_DAMAGE_MIN
            then TOXIC_DAMAGE_MIN
            elseif raw > TOXIC_DAMAGE_MAX then TOXIC_DAMAGE_MAX
            else raw
    end

    local damage_amounts: { [string]: number } = {}
    if oxy_dmg > oxy_heal then
        damage_amounts.oxy = oxy_dmg - oxy_heal
    elseif oxy_heal > oxy_dmg and (snapshot.pools.oxy or 0.0) > 0.0 then
        sim.healing.apply({
            target = body,
            amounts = { oxy = oxy_heal - oxy_dmg },
        })
    end
    if tox_dmg > 0.0 then
        damage_amounts.tox = tox_dmg
    end
    if damage_amounts.oxy ~= nil or damage_amounts.tox ~= nil then
        sim.damage.apply({
            target = body,
            amounts = damage_amounts,
        })
    end

    local lungs = sim.resolve(pending.lungs_ref)
    if lungs ~= nil and lungs.alive then
        local bkey = entity_key(body)
        for _, rule in INHALE_RULES do
            local substance = rule.id
            local take = drawn_of(pending, drawn_mol, substance) * rule.fraction * scale
            if take > INHALE_EPSILON then
                sim.matter.transfer({
                    from = lungs,
                    to = body,
                    phases = GAS_PHASES,
                    substance = substance,
                    amount = take,
                    channel = "circulation",
                    reason = "inhale",
                })
                local seen_key = bkey .. ":" .. substance
                if not inhaled_seen[seen_key] then
                    inhaled_seen[seen_key] = true
                    sim.ledger.record({
                        kind = LEDGER_INHALED,
                        fields = { target = body, substance = substance },
                    })
                end
            end
        end
    end

    if pending.tank_ref ~= nil then
        local tank = sim.resolve(pending.tank_ref)
        if tank ~= nil and tank.alive and is_supply(body, tank) then
            local tank_read = sim.matter_read(tank)
            write_supply_kpa(body, if tank_read ~= nil then tank_read.pressure_kpa else 0.0)
            notify_internals_listeners(body)
        end
    end
end

local function on_location_changed(ev: EntityLocationChangedPayload): ()
    if next(supply_by_body) == nil and next(body_by_tank) == nil then
        return
    end
    local moved_key = entity_key(ev.entity)
    local tank_owner_key = body_by_tank[moved_key]
    if tank_owner_key ~= nil then
        local entry = supply_by_body[tank_owner_key]
        if entry ~= nil then
            revalidate_entry(tank_owner_key, entry, nil)
        end
    end
    if ev.from_holder ~= nil then
        local holder_key = entity_key(ev.from_holder)
        local entry = supply_by_body[holder_key]
        if entry ~= nil then
            revalidate_entry(holder_key, entry, nil)
        end
    end
    local self_entry = supply_by_body[moved_key]
    if self_entry ~= nil then
        revalidate_entry(moved_key, self_entry, nil)
    end
end

local function reset_round(): ()
    supply_by_body = {}
    body_by_tank = {}
    pending_strokes = {}
    inhaled_seen = {}
    next_stroke_token = 0
end

function breathing.register(): ()
    if registered then
        return
    end
    registered = true

    sim.define("entity_field", WASTE_OVERLOAD_FIELD, {
        schema = "float",
        replicate = "server",
    })
    sim.define("message", MSG_NO_APPARATUS, { placeholders = {} })
    sim.define("message", MSG_NOT_CARRIED, { placeholders = {} })
    sim.define("message", MSG_SUPPLY_LOST, { placeholders = {} })
    sim.define("message", MSG_VALVE_OPEN, { placeholders = { "tank" } })
    sim.define("message", MSG_VALVE_SHUT, { placeholders = { "tank" } })

    local breath_timer = sim.define("timer", BREATH_TIMER_ID, { scope = "entity" })
    breath_timer:handle("timer.fire", { kind = "react" }, on_timer_fire)

    sim.handle("round.bootstrap", { kind = "react" }, reset_round)
    sim.handle("bellows.stroke.done", { kind = "react" }, on_stroke_done)
    sim.handle("entity.location.changed", { kind = "react" }, on_location_changed)
    sim.handle("entity.despawn.done", { kind = "react" }, revalidate_all_supplies)
    sim.handle("matter.rupture.done", { kind = "react" }, revalidate_all_supplies)
end

return breathing
