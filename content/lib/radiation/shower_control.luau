-- Wall-mounted shower configuration, physical-only manipulation guard,
-- animated spray overlay selection, and dynamic heater wattage control.
-- Persists all per-fixture settings in server-replicated `sim.field` slots.
local shower_control = {}

export type ShowerConfig = {
    flow_lpm: number,
    heater_on: boolean,
    temp_c: number,
}

type ReadNumber = { value: number }

shower_control.FLOW_LPM_FIELD = "lunatic/tfs:shower_flow_lpm"
shower_control.HEATER_ON_FIELD = "lunatic/tfs:shower_heater_on"
shower_control.TEMP_C_FIELD = "lunatic/tfs:shower_temp_c"

shower_control.DEFAULT_FLOW_LPM = 10
shower_control.MIN_FLOW_LPM = 0
shower_control.MAX_FLOW_LPM = 50

shower_control.DEFAULT_TEMP_C = 40
shower_control.MIN_TEMP_C = 1
shower_control.MAX_TEMP_C = 99

shower_control.MANUAL_ONLY_KEY = "lunatic/tfs:entity.shower.manual_only"

local ABSOLUTE_ZERO_C = 273.15
local DRAW_EPSILON_W = 0.5
local LIQUID_EPSILON_MOL = 1e-4
local CLICK_SOUND = "click"

local DRAW_W_KEYS: { string } = table.freeze({ "draw_w" })
local panel_actions_table: { [string]: number } = {
    heater_on = 0,
    flow_lpm = 16,
    temp_c = 16,
}
local PANEL_ACTIONS: { [string]: number } = table.freeze(panel_actions_table)
local water_layer_table: { [string]: string } = {
    north = "shower_water_n",
    northeast = "shower_water_n",
    northwest = "shower_water_n",
    south = "shower_water_s",
    southeast = "shower_water_s",
    southwest = "shower_water_s",
    east = "shower_water_e",
    west = "shower_water_w",
}
local WATER_LAYER_BY_FACING: { [string]: string } = table.freeze(water_layer_table)

local function clamp_number(value: number, low: number, high: number): number
    if value < low then
        return low
    elseif value > high then
        return high
    end
    return value
end

local function parse_finite_number(raw: string?): number?
    if type(raw) ~= "string" then
        return nil
    end
    local parsed = tonumber(raw)
    if parsed == nil or parsed ~= parsed or parsed == math.huge or parsed == -math.huge then
        return nil
    end
    return parsed
end

local function water_layer_for(shower: Handle): string
    local facing = shower.facing
    if facing ~= nil then
        local chosen = WATER_LAYER_BY_FACING[facing]
        if chosen ~= nil then
            return chosen
        end
    end
    return "shower_water_s"
end

local function feed_status(reading: MatterRead?): (boolean, number?)
    if reading == nil then
        return false, nil
    end
    local liquid_moles = 0.0
    for _, entry in reading.contents do
        liquid_moles += entry.liquid or 0.0
    end
    if liquid_moles <= LIQUID_EPSILON_MOL then
        return false, nil
    end
    return true, reading.temp_k - ABSOLUTE_ZERO_C
end

local function read_config(shower: Handle): ShowerConfig
    local raw_flow = sim.field.get(shower, shower_control.FLOW_LPM_FIELD)
    local raw_heater = sim.field.get(shower, shower_control.HEATER_ON_FIELD)
    local raw_temp = sim.field.get(shower, shower_control.TEMP_C_FIELD)
    local flow_lpm = if type(raw_flow) == "number"
        then clamp_number(raw_flow, shower_control.MIN_FLOW_LPM, shower_control.MAX_FLOW_LPM)
        else shower_control.DEFAULT_FLOW_LPM
    local temp_c = if type(raw_temp) == "number"
        then clamp_number(raw_temp, shower_control.MIN_TEMP_C, shower_control.MAX_TEMP_C)
        else shower_control.DEFAULT_TEMP_C
    return {
        flow_lpm = flow_lpm,
        heater_on = raw_heater == true,
        temp_c = temp_c,
    }
end
shower_control.read_config = read_config

local function build_view(shower: Handle, reading: MatterRead?): { [string]: any }
    local config = read_config(shower)
    local wet, supply_c = feed_status(reading)
    return {
        kind = "shower",
        on = shower.state == "on",
        wet = wet,
        supply_c = supply_c,
        powered = sim.is_powered(shower),
        flow_lpm = config.flow_lpm,
        flow_min = shower_control.MIN_FLOW_LPM,
        flow_max = shower_control.MAX_FLOW_LPM,
        heater_on = config.heater_on,
        temp_c = config.temp_c,
        temp_min = shower_control.MIN_TEMP_C,
        temp_max = shower_control.MAX_TEMP_C,
    }
end

local function set_water_overlay(shower: Handle, flowing: boolean): ()
    if not shower.alive then
        return
    end
    local layers: { string } = if flowing then { water_layer_for(shower) } else {}
    sim.appearance.set_layers({ subject = shower, layers = layers })
end
shower_control.set_water_overlay = set_water_overlay

local function set_draw_w(shower: Handle, watts: number): ()
    if not shower.alive then
        return
    end
    local target = if watts > 0.0 then watts else 0.0
    local props = sim.property.read(shower, DRAW_W_KEYS)
    local row = if props ~= nil then props.draw_w :: ReadNumber? else nil
    local current = if row ~= nil and type(row.value) == "number" then row.value else 0.0
    if target == 0.0 and current == 0.0 then
        return
    end
    local same_sign = (target > 0.0) == (current > 0.0)
    local diff = target - current
    if diff < 0.0 then
        diff = -diff
    end
    if same_sign and diff <= DRAW_EPSILON_W then
        return
    end
    sim.property.set({ subject = shower, values = { draw_w = target } })
end
shower_control.set_draw_w = set_draw_w

local function read_port(shower: Handle): MatterRead?
    local port = shower:matter_port("back")
    if port == nil then
        return nil
    end
    return sim.matter_read(port)
end

local function refresh_ui(shower: Handle, reading: MatterRead?): ()
    if not shower.alive then
        return
    end
    ui.update_all({
        owner = shower,
        view = build_view(shower, reading),
        actions = PANEL_ACTIONS,
    })
end
shower_control.refresh_ui = refresh_ui

function shower_control.open_panel(actor: Handle, shower: Handle, reading: MatterRead?): ()
    if not actor.alive or not shower.alive then
        return
    end
    ui.open({
        viewer = actor,
        owner = shower,
        view = build_view(shower, reading),
        actions = PANEL_ACTIONS,
        live = { keys = DRAW_W_KEYS },
        usable_while_unpowered = true,
    })
end

function shower_control.can_manually_operate(actor: Handle, shower: Handle): boolean
    if not actor.alive or not shower.alive then
        return false
    end
    if not sim.entity.in_reach(actor, shower) then
        return false
    end
    local body = sim.body.read(actor)
    if body == nil or body.plan == "observer" or body.plan == "room_observer" then
        return false
    end
    if not body.animate or not body.controllable or not body.grasping then
        return false
    end
    local manipulation = sim.capacity(actor, "manipulation")
    return manipulation ~= nil and manipulation > 0
end

function shower_control.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local action = ev.action
    if PANEL_ACTIONS[action] == nil then
        return { replaced = false }
    end
    local shower = ev.subject
    if not shower_control.can_manually_operate(ev.actor, shower) then
        if ev.actor.alive then
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg(shower_control.MANUAL_ONLY_KEY, {}),
            })
        end
        return true
    end
    local config = read_config(shower)
    local changed = false
    if action == "heater_on" then
        local next_on = not config.heater_on
        sim.field.set({ entity = shower, key = shower_control.HEATER_ON_FIELD, value = next_on })
        if not next_on then
            set_draw_w(shower, 0.0)
        end
        changed = true
    elseif action == "flow_lpm" then
        local parsed = parse_finite_number(ev.value)
        if parsed == nil then
            return true
        end
        local clamped = clamp_number(parsed, shower_control.MIN_FLOW_LPM, shower_control.MAX_FLOW_LPM)
        sim.field.set({ entity = shower, key = shower_control.FLOW_LPM_FIELD, value = clamped })
        if clamped <= 0 then
            set_water_overlay(shower, false)
            set_draw_w(shower, 0.0)
        end
        changed = clamped ~= config.flow_lpm
    elseif action == "temp_c" then
        local parsed = parse_finite_number(ev.value)
        if parsed == nil then
            return true
        end
        local clamped = clamp_number(parsed, shower_control.MIN_TEMP_C, shower_control.MAX_TEMP_C)
        sim.field.set({ entity = shower, key = shower_control.TEMP_C_FIELD, value = clamped })
        changed = clamped ~= config.temp_c
    end
    if changed then
        sim.sound.play({ sound = CLICK_SOUND, at = ev.at })
    end
    refresh_ui(shower, read_port(shower))
    return true
end

function shower_control.on_flow_source(ev: FlowSourceDonePayload): ()
    local shower = ev.subject
    if not shower.alive then
        return
    end
    if not sim.is_powered(shower) then
        set_draw_w(shower, 0.0)
    end
    refresh_ui(shower, read_port(shower))
end

function shower_control.register_fields(): ()
    sim.define("entity_field", shower_control.FLOW_LPM_FIELD, {
        schema = "float",
        replicate = "server",
    })
    sim.define("entity_field", shower_control.HEATER_ON_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", shower_control.TEMP_C_FIELD, {
        schema = "float",
        replicate = "server",
    })
end

return shower_control
