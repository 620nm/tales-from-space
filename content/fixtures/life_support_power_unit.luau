local media_drive = require("@lib/media_drive")

-- Life support power unit behavior: screwdriver maintenance panel, cell
-- insertion/removal, closed-panel cell concealment, LED state tracking, and
-- examine readout.
local content = { id = "life_support_power_unit" }

local OPEN_FIELD = "lunatic/tfs:lspu_open"
local CELL_SEAT = "cell"

local cell_sprites: { [string]: string } = {
    power_cell = "power_cell_tier_1",
    ["power_cell.tier_2"] = "power_cell_tier_2",
    ["power_cell.tier_3"] = "power_cell_tier_3",
    ["power_cell.tier_4"] = "power_cell_tier_4",
    ["power_cell.tier_5"] = "power_cell_tier_5",
}
local CELL_SPRITES = table.freeze(cell_sprites)

type PendingCellNotice = {
    actor: Handle,
    at: TileAddress,
    key: string,
    cell: string,
}

type LspuLightSpec = {
    color: string,
    range: number,
    power: number,
    pulse_period_s: number,
    pulse_min: number?,
}

-- Color-coordinated dim LED ambient lighting matching the LSPU's status_led
-- pixels (green grid, amber battery, red unpowered) and 0.4 s (200 ms +
-- 200 ms) blink cycle on the three active/demand states.
local LSPU_LIGHTS: { [string]: LspuLightSpec } = table.freeze({
    powered_ready = table.freeze({
        color = "#50E85A",
        range = 1.8,
        power = 0.20,
        pulse_period_s = 0,
    }) :: LspuLightSpec,
    powered_active = table.freeze({
        color = "#50E85A",
        range = 1.9,
        power = 0.22,
        pulse_period_s = 0.4,
        pulse_min = 0.55,
    }) :: LspuLightSpec,
    battery_ready = table.freeze({
        color = "#F0C83C",
        range = 1.8,
        power = 0.20,
        pulse_period_s = 0,
    }) :: LspuLightSpec,
    battery_active = table.freeze({
        color = "#F0C83C",
        range = 1.9,
        power = 0.22,
        pulse_period_s = 0.4,
        pulse_min = 0.55,
    }) :: LspuLightSpec,
    unpowered = table.freeze({
        color = "#E05A5A",
        range = 1.7,
        power = 0.16,
        pulse_period_s = 0,
    }) :: LspuLightSpec,
    unpowered_demand = table.freeze({
        color = "#E86440",
        range = 1.9,
        power = 0.22,
        pulse_period_s = 0.4,
        pulse_min = 0.55,
    }) :: LspuLightSpec,
}) :: { [string]: LspuLightSpec }

local pending_notices: { [RequestId]: PendingCellNotice } = {}

local function sync_light(unit: Handle, state: string): ()
    local spec = LSPU_LIGHTS[state]
    if spec == nil then
        return
    end
    local cur = sim.light.read(unit)
    local needs_update = cur == nil or not cur.enabled or cur.color ~= spec.color
    if not needs_update and cur ~= nil then
        local cur_period = cur.pulse_period_s or 0
        local dr = cur.range - spec.range
        local dp = cur.power - spec.power
        local dper = cur_period - spec.pulse_period_s
        needs_update = dr > 1e-4
            or dr < -1e-4
            or dp > 1e-4
            or dp < -1e-4
            or dper > 1e-4
            or dper < -1e-4
        if not needs_update and spec.pulse_period_s > 0 then
            -- `LightPulse::floor` quantizes to u8 (1/255 ≈ 0.00392), so compare above half a step.
            local dm = (cur.pulse_min or 0) - (spec.pulse_min or 0)
            needs_update = dm > 1e-2 or dm < -1e-2
        end
    end
    if needs_update then
        sim.light.set({
            entity = unit,
            enabled = true,
            color = spec.color,
            range = spec.range,
            power = spec.power,
            pulse_period_s = spec.pulse_period_s,
            pulse_min = spec.pulse_min,
        })
    end
end

local function within_one_tile(first: TileAddress, second: TileAddress): boolean
    if first.instance ~= second.instance or first.z ~= second.z then
        return false
    end
    local dx = first.x - second.x
    local dy = first.y - second.y
    return dx >= -1 and dx <= 1 and dy >= -1 and dy <= 1
end

local function can_reach(actor: Handle, unit: Handle): boolean
    local actor_tile = actor.tile
    local unit_tile = unit.tile
    return actor_tile ~= nil
        and unit_tile ~= nil
        and within_one_tile(actor_tile, unit_tile)
        and sim.query.crossing(actor, unit, "sight")
end

local function seated_cell(unit: Handle): Handle?
    return sim.seat.contents(unit, CELL_SEAT)[1]
end

local function cell_overlays(cell: Handle, charge_j: number?, capacity_j: number?): { string }
    local sprite = CELL_SPRITES[cell.prototype or ""]
    if sprite == nil then
        return {}
    end
    local layers: { string } = { sprite }
    local charge = charge_j
    local capacity = capacity_j
    if charge == nil or capacity == nil then
        local store = sim.flow.store(cell)
        if store ~= nil then
            charge = store.charge_j
            capacity = store.capacity_j
        end
    end
    if charge ~= nil and capacity ~= nil and capacity > 0 and charge >= 0.01 then
        if (100 * charge / capacity) >= 99.5 then
            layers[#layers + 1] = "power_cell_led_full"
        else
            layers[#layers + 1] = "power_cell_led_mid"
        end
    end
    return layers
end

local function led_state(relay: FlowRelay?): string
    if relay == nil then
        return "unpowered"
    end
    if relay.mode == "grid" then
        if relay.active or relay.recharging then
            return "powered_active"
        end
        return "powered_ready"
    end
    if relay.mode == "battery" then
        if not relay.has_store then
            if relay.demand then
                return "unpowered_demand"
            end
            return "unpowered"
        end
        if relay.active then
            return "battery_active"
        end
        return "battery_ready"
    end
    if relay.has_store and not relay.store_empty then
        return "battery_ready"
    end
    if relay.demand then
        return "unpowered_demand"
    end
    return "unpowered"
end

local function led_overlay_sprite(unit: Handle, state: string): string
    local facing = unit.facing
    local axis = if facing == "east" or facing == "west" then "ew" else "ns"
    return "lspu_led_" .. state .. "_" .. axis
end

local function sync_visuals(
    unit: Handle,
    relay_override: FlowRelay?,
    open_override: boolean?
): ()
    if not unit.alive then
        return
    end
    local open = if open_override ~= nil
        then open_override
        else sim.field.get(unit, OPEN_FIELD) == true
    local cell = seated_cell(unit)
    local relay = relay_override or sim.flow.relay(unit)
    local state = led_state(relay)

    if open then
        local want_state = if cell ~= nil then "open_cell" else "open_empty"
        if unit.state ~= want_state then
            sim.appearance.set_state({ entity = unit, state = want_state })
        end
        local layers: { string }
        if cell ~= nil then
            local charge_j: number? = if relay_override ~= nil then relay_override.charge_j else nil
            local capacity_j: number? = if relay_override ~= nil then relay_override.capacity_j else nil
            layers = cell_overlays(cell, charge_j, capacity_j)
        else
            layers = {}
        end
        layers[#layers + 1] = led_overlay_sprite(unit, state)
        sim.appearance.set_layers({ subject = unit, layers = layers })
        sync_light(unit, state)
        return
    end

    if unit.state ~= state then
        sim.appearance.set_state({ entity = unit, state = state })
    end
    -- Internal cells stay strictly hidden while the panel is closed.
    sim.appearance.set_layers({ subject = unit, layers = {} })
    sync_light(unit, state)
end

local function eject_cell(unit: Handle, cell: Handle, actor: Handle, at: TileAddress): ()
    local hand = media_drive.free_hand(actor, nil)
    local req: RequestId? = nil
    if hand ~= nil then
        req = sim.entity.transfer({
            entity = cell,
            to = { holder = actor, seat = hand },
            reason = "lspu_cell_remove",
        })
    else
        local landing = unit.tile or actor.tile or at
        if landing ~= nil then
            req = sim.entity.transfer({
                entity = cell,
                to = landing,
                reason = "lspu_cell_remove",
            })
        end
    end
    if req ~= nil then
        pending_notices[req] = {
            actor = actor,
            at = at,
            key = "lunatic/tfs:entity.life_support_power_unit.cell_removed",
            cell = cell.name or cell.prototype or "?",
        }
    end
end

local function handle_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local unit, actor, held = ev.subject, ev.actor, ev.implement
    if ev.gesture ~= "primary" then
        return { replaced = false }
    end
    if unit == nil or actor == nil or not unit.alive or not actor.alive then
        return true
    end
    if not can_reach(actor, unit) then
        return true
    end

    local open = sim.field.get(unit, OPEN_FIELD) == true

    if held ~= nil and held.prototype == "screwdriver" then
        local next_open = not open
        sim.field.set({ entity = unit, key = OPEN_FIELD, value = next_open })
        sim.sound.play({ sound = "click", at = ev.at })
        sim.message.send({
            recipient = actor,
            message = sim.msg(
                if next_open
                    then "lunatic/tfs:entity.life_support_power_unit.panel_opened"
                    else "lunatic/tfs:entity.life_support_power_unit.panel_closed",
                {}
            ),
        })
        sync_visuals(unit, nil, next_open)
        return true
    end

    if not open then
        return { replaced = false }
    end

    if held == nil then
        local cell = seated_cell(unit)
        if cell ~= nil then
            eject_cell(unit, cell, actor, ev.at)
        end
        return true
    end

    if unit:item_slot_accepts(CELL_SEAT, held) then
        if seated_cell(unit) ~= nil then
            sim.message.send({
                recipient = actor,
                message = sim.msg("lunatic/tfs:entity.life_support_power_unit.bay_occupied", {}),
            })
            return true
        end
        local req = sim.entity.transfer({
            entity = held,
            to = { holder = unit, seat = CELL_SEAT },
            reason = "lspu_cell_insert",
        })
        if req ~= nil then
            pending_notices[req] = {
                actor = actor,
                at = ev.at,
                key = "lunatic/tfs:entity.life_support_power_unit.cell_inserted",
                cell = held.name or held.prototype or "?",
            }
        end
        return true
    end

    return { replaced = false }
end

local function handle_relay_done(ev: FlowRelayDonePayload): ()
    sync_visuals(ev.subject, {
        mode = ev.mode,
        active = ev.active,
        demand = ev.demand,
        recharging = ev.recharging,
        has_store = ev.has_store,
        store_empty = ev.store_empty,
        charge_j = ev.charge_j,
        capacity_j = ev.capacity_j,
    }, nil)
end

local function examine_status_key(relay: FlowRelay?): string
    if relay == nil then
        return "lunatic/tfs:entity.life_support_power_unit.examine_unpowered"
    end
    if relay.mode == "grid" then
        if relay.recharging then
            return "lunatic/tfs:entity.life_support_power_unit.examine_recharging"
        end
        return "lunatic/tfs:entity.life_support_power_unit.examine_grid"
    end
    if relay.mode == "battery" then
        if relay.has_store then
            return "lunatic/tfs:entity.life_support_power_unit.examine_battery"
        end
        return "lunatic/tfs:entity.life_support_power_unit.examine_unpowered"
    end
    if relay.has_store and not relay.store_empty then
        return "lunatic/tfs:entity.life_support_power_unit.examine_battery"
    end
    return "lunatic/tfs:entity.life_support_power_unit.examine_unpowered"
end

local function handle_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines: { ExamineLineRow } = {}
    for _, line in ev.lines do
        lines[#lines + 1] = line
    end
    local unit = ev.subject
    if unit == nil then
        return { lines = lines }
    end
    local open = sim.field.get(unit, OPEN_FIELD) == true
    if open then
        local cell = seated_cell(unit)
        if cell == nil then
            lines[#lines + 1] = {
                key = "lspu_bay",
                message = sim.msg("lunatic/tfs:entity.life_support_power_unit.examine_open_empty", {}),
            }
        else
            local store = sim.flow.store(cell)
            local pct = if store ~= nil and store.capacity_j > 0
                then (100 * store.charge_j / store.capacity_j + 0.5) // 1
                else 0
            lines[#lines + 1] = {
                key = "lspu_bay",
                message = sim.msg("lunatic/tfs:entity.life_support_power_unit.examine_open_cell", {
                    cell = cell.name or cell.prototype or "?",
                    percent = sim.qty(pct, "percent", { precision = "integer" }),
                }),
            }
        end
    end
    lines[#lines + 1] = {
        key = "lspu_status",
        message = sim.msg(examine_status_key(sim.flow.relay(unit)), {}),
    }
    return { lines = lines }
end

local function maybe_sync_holder(holder: Handle?, seat: string?): ()
    if
        seat == CELL_SEAT
        and holder ~= nil
        and holder.alive
        and holder.prototype == content.id
    then
        sync_visuals(holder, nil, nil)
    end
end

local function handle_transfer_done(ev: EntityTransferDonePayload): ()
    local notice = pending_notices[ev.request]
    pending_notices[ev.request] = nil
    if ev.result ~= "done" then
        return
    end
    if notice ~= nil and notice.actor.alive then
        sim.sound.play({ sound = "click", at = notice.at })
        sim.message.send({
            recipient = notice.actor,
            message = sim.msg(notice.key, { cell = notice.cell }),
        })
    end
    maybe_sync_holder(ev.holder, ev.seat)
    maybe_sync_holder(ev.from_holder, ev.from_seat)
end

if sim ~= nil then
    sim.define("entity_field", OPEN_FIELD, { schema = "bool", replicate = "server" })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.panel_opened", { placeholders = {} })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.panel_closed", { placeholders = {} })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.bay_occupied", { placeholders = {} })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.cell_inserted", {
        placeholders = { "cell" },
    })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.cell_removed", {
        placeholders = { "cell" },
    })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.examine_open_empty", { placeholders = {} })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.examine_open_cell", {
        placeholders = { "cell", "percent" },
    })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.examine_grid", { placeholders = {} })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.examine_recharging", { placeholders = {} })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.examine_battery", { placeholders = {} })
    sim.define("message", "lunatic/tfs:entity.life_support_power_unit.examine_unpowered", { placeholders = {} })

    local definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    definition:handle("entity.initialize.done", { kind = "react" }, function(ev)
        local entity = ev.entity
        local state = entity.state
        local initial_open = state == "open_empty" or state == "open_cell"
        if initial_open then
            sim.field.set({ entity = entity, key = OPEN_FIELD, value = true })
        end
        sync_visuals(entity, nil, initial_open)
    end)
    definition:handle("interaction.use", { kind = "replace", route = "interact" }, handle_use)
    definition:handle("flow.relay.done", { kind = "react" }, handle_relay_done)
    definition:handle("examine.lines", { kind = "transform" }, handle_examine)

    sim.handle("entity.transfer.done", { kind = "react" }, handle_transfer_done)
    sim.handle("round.bootstrap", { kind = "react" }, function()
        table.clear(pending_notices)
    end)
end

return content
