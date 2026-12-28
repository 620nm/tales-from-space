-- Atmospheric device readings and the existing safe controls for linked vents and alarms.
local air_alarm_control = require("@lib/atmos/air_alarm_control")
local air_alarm_modes = require("@lib/atmos/air_alarm_modes")
local air_alarm_network = require("@lib/atmos/air_alarm_network")
local device_link = require("@lib/device_link")
local ui_label = require("@lib/ui_label")

local atmos = {}

export type Reading = {
    keyed: {
        reference: { pack: string },
        args: { { name: string, value: { plain: string } | { ref: { pack: string } } } },
    },
}
export type Operation = { id: string, label: ui_label.PackLabel }

local UI = "lunatic/tfs:ui.station_ai."
local STATUS_FIELD = air_alarm_control.STATUS_FIELD

local function label(key: string): ui_label.PackLabel
    return ui_label.pack(UI .. key)
end

local function numeric_reading(key: string, value: number, unit: string): Reading
    return {
        keyed = {
            reference = { pack = UI .. key },
            args = {
                { name = "value", value = { plain = string.format("%.1f", value) } },
                { name = "unit", value = { plain = unit } },
            },
        },
    }
end

local function coordinate_reading(
    key: string,
    tile: TileAddress,
    value: number,
    unit: string
): Reading
    return {
        keyed = {
            reference = { pack = UI .. key },
            args = {
                { name = "x", value = { plain = tostring(tile.x) } },
                { name = "y", value = { plain = tostring(tile.y) } },
                { name = "value", value = { plain = string.format("%.1f", value) } },
                { name = "unit", value = { plain = unit } },
            },
        },
    }
end

local function mode_reading(mode: air_alarm_modes.AlarmModeSpec): Reading
    return {
        keyed = {
            reference = { pack = UI .. "reading.alarm.mode" },
            args = { { name = "mode", value = { ref = { pack = mode.label_key } } } },
        },
    }
end

local function online(target: Handle, link: LinkState): boolean
    return target.alive and link.state == "online" and not link.suspended
end

local function is_alarm(target: Handle, link: LinkState): boolean
    return link.class == "atmos_alarm"
        or sim.field.has(target, STATUS_FIELD)
        or sim.field.has(target, air_alarm_control.THRESHOLDS_FIELD)
end

local function sensed_hazard(read: SenseRead): HazardLevel
    local worst: HazardLevel = "none"
    for _, sample in { read.self, read.n, read.e, read.s, read.w } do
        if sample.hazard == "deadly" then
            return "deadly"
        elseif sample.hazard == "unbreathable" then
            worst = "unbreathable"
        end
    end
    return worst
end

local function append_sample(out: { Reading }, location: string, sample: SenseSample?): ()
    if sample == nil then
        return
    end
    out[#out + 1] = numeric_reading("reading." .. location .. ".pressure", sample.kpa, "kPa")
    out[#out + 1] = numeric_reading(
        "reading." .. location .. ".breathable_pressure",
        sample.breathKpa,
        "kPa"
    )
    out[#out + 1] = numeric_reading("reading." .. location .. ".temperature", sample.tempK, "K")
end

local function append_sense(out: { Reading }, read: SenseRead): ()
    append_sample(out, "self", read.self)
    append_sample(out, "north", read.n)
    append_sample(out, "east", read.e)
    append_sample(out, "south", read.s)
    append_sample(out, "west", read.w)
end

local function add_operation(out: { Operation }, id: string, key: string): ()
    out[#out + 1] = { id = id, label = label(key) }
end

-- Labels the alarm's current alert state from its disclosed status record.
function atmos.status(target: Handle, link: LinkState): (ui_label.PackLabel?, boolean)
    if not online(target, link) then
        return label("device.offline"), true
    end
    if is_alarm(target, link) then
        if not sim.is_powered(target) then
            return label("alarm.unpowered"), true
        end
        local value = sim.field.get(target, STATUS_FIELD)
        if type(value) == "table" then
            if value.manual_alarm == true or value.danger == "hazard" then
                return label("alarm.hazard"), true
            elseif value.danger == "warning" then
                return label("alarm.warning"), true
            end
        end
        return label(if device_link.locked(target) then "alarm.locked" else "alarm.clear"), false
    end
    local sensed = sim.sense.read(target)
    -- Vents and scrubbers sense their own tile too: their run state comes below.
    local air = sim.atmos.read(target)
    if sensed ~= nil then
        local hazard = sensed_hazard(sensed)
        if hazard ~= "none" then
            return label("sensor." .. hazard), true
        end
        if air == nil and sim.door.state(target) == nil then
            return label("sensor.online"), false
        end
    end
    if air ~= nil then
        if not air.powered then
            return label("atmos.unpowered"), true
        elseif air.on then
            return label("atmos.running"), false
        end
        return label("atmos.stopped"), false
    end
    return nil, false
end

function atmos.detail(target: Handle, link: LinkState): { Reading }
    local out: { Reading } = {}
    if not online(target, link) then
        return out
    end

    local air = sim.atmos.read(target)
    if air ~= nil then
        out[#out + 1] = numeric_reading("reading.atmos.pressure", air.pressure_kpa, "kPa")
        out[#out + 1] = numeric_reading("reading.atmos.target_pressure", air.target_kpa, "kPa")
        out[#out + 1] = numeric_reading(
            "reading.atmos.release_pressure",
            air.release_below_kpa,
            "kPa"
        )
        out[#out + 1] = numeric_reading(
            "reading.atmos.siphon_pressure",
            air.siphon_above_kpa,
            "kPa"
        )
    end

    local sensed = sim.sense.read(target)
    if sensed ~= nil then
        append_sense(out, sensed)
    end

    if is_alarm(target, link) then
        local status = sim.field.get(target, STATUS_FIELD)
        if type(status) == "table" and type(status.mode) == "string" then
            local mode = air_alarm_modes.MODE_BY_ID[status.mode]
            if mode ~= nil then
                out[#out + 1] = mode_reading(mode)
            end
        end
        local tile = target.tile
        if tile ~= nil then
            local local_air = sim.matter_read(tile.matter)
            if local_air ~= nil then
                out[#out + 1] = numeric_reading(
                    "reading.alarm.pressure",
                    local_air.pressure_kpa,
                    "kPa"
                )
                out[#out + 1] = numeric_reading(
                    "reading.alarm.temperature",
                    local_air.temp_k,
                    "K"
                )
            end
        end
        local fixtures = air_alarm_network.air_beside(target, link)
        for _, fixture in fixtures do
            local fixture_tile = fixture.entity.tile
            if fixture_tile ~= nil then
                out[#out + 1] = coordinate_reading(
                    "reading.alarm.neighbor_pressure",
                    fixture_tile,
                    fixture.read.pressure_kpa,
                    "kPa"
                )
                out[#out + 1] = coordinate_reading(
                    "reading.alarm.neighbor_temperature",
                    fixture_tile,
                    fixture.read.temp_k,
                    "K"
                )
            end
        end
    end
    return out
end

function atmos.operations(target: Handle, link: LinkState): { Operation }
    local out: { Operation } = {}
    if not online(target, link) then
        return out
    end
    if is_alarm(target, link) then
        if not sim.is_powered(target) then
            return out
        end
        local status = sim.field.get(target, STATUS_FIELD)
        local emagged = type(status) == "table" and status.emagged == true
        for _, mode in air_alarm_modes.MODES do
            if not mode.emag or emagged then
                out[#out + 1] = { id = mode.action_key, label = ui_label.pack(mode.label_key) }
            end
        end
        if type(status) == "table" and status.manual_alarm == true then
            add_operation(out, "alarm_reset", "operation.alarm.reset")
        else
            add_operation(out, "alarm_trigger", "operation.alarm.trigger")
        end
        return out
    end
    local air = sim.atmos.read(target)
    if air ~= nil and air.powered then
        add_operation(
            out,
            if air.on then "atmos.off" else "atmos.on",
            if air.on then "operation.atmos.stop" else "operation.atmos.start"
        )
    end
    return out
end

function atmos.operate(actor: Handle, target: Handle, op: string): boolean
    if not actor.alive or not target.alive then
        return false
    end
    local link = sim.link_state(target)
    if link == nil or not online(target, link) then
        return false
    end
    if is_alarm(target, link) then
        local mode = air_alarm_modes.MODE_BY_ACTION[op]
        if mode == nil and op ~= "alarm_trigger" and op ~= "alarm_reset" then
            return false
        end
        return air_alarm_control.station_order(actor, target, op)
    end
    if op ~= "atmos.on" and op ~= "atmos.off" then
        return false
    end
    local air = sim.atmos.read(target)
    if air == nil or not air.powered or air.on == (op == "atmos.on") then
        return false
    end
    return sim.property.set({
        subject = target,
        values = { on = op == "atmos.on" },
        remote = true,
    }) == nil
end

return atmos
