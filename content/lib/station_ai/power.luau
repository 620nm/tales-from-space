-- APNs expose live power stores. A selected rotor supplies its own readings
-- through the addressed turbine service.
local telemetry = require("@lib/station_ai/telemetry")
local atmos = require("@lib/station_ai/atmos")
local turbine_service = require("@lib/power/turbine_service")
local ui_label = require("@lib/ui_label")

local power = {}

type Reading = atmos.Reading
type Operation = { id: string, label: ui_label.PackLabel }

local UI = "lunatic/tfs:ui.station_ai."
local TRIPPED_FIELD = "gates.tripped"

local function label(key: string): ui_label.PackLabel
    return ui_label.pack(UI .. key)
end

local function link_online(link: LinkState): boolean
    return link.state == "online" and not link.suspended
end

local function tripped(target: Handle): boolean?
    local properties = sim.property.read(target, { TRIPPED_FIELD })
    local row = if properties ~= nil then properties[TRIPPED_FIELD] else nil
    if type(row) ~= "table" or type(row.value) ~= "boolean" then
        return nil
    end
    return row.value
end

local function finite(value: number): boolean
    return value == value and value ~= math.huge and value ~= -math.huge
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

local function append_reference(
    out: { Reading },
    key: string,
    argument: string,
    reference: string
): ()
    out[#out + 1] = {
        keyed = {
            reference = { pack = UI .. key },
            args = { { name = argument, value = { ref = { pack = UI .. reference } } } },
        },
    }
end

local function apn_status(target: Handle): (ui_label.PackLabel, boolean)
    local store = sim.flow.store(target)
    if store == nil then
        return label("power.status_unknown"), true
    end

    local is_tripped = tripped(target)
    if is_tripped == nil then
        return label("power.status_unknown"), true
    elseif is_tripped then
        return label("power.tripped"), true
    elseif store.master == false then
        return label("power.disabled"), false
    elseif not store.unlimited and store.charge_j <= 0 then
        return label("power.empty"), true
    elseif store.on_reserve then
        return label("power.reserve"), true
    elseif store.charging == "charging" then
        return label("power.charging"), false
    elseif store.charging == "full" then
        return label("power.full"), false
    end
    return label("power.online"), false
end

-- Returns a condition and alert flag for APNs and connected turbine devices.
function power.status(target: Handle, link: LinkState): (ui_label.PackLabel?, boolean)
    if not target.alive then
        return nil, false
    end

    local prototype = target.prototype
    if prototype == "apn" then
        if not link_online(link) then
            return label("power.offline"), true
        end
        return apn_status(target)
    elseif prototype == "steam_core" then
        if link_online(link) then
            return label("turbine.device_online"), false
        end
        return label("turbine.offline"), true
    elseif prototype == "turbine_computer" then
        if link_online(link) then
            return label("turbine.console_online"), false
        end
        return label("turbine.offline"), true
    end
    return nil, false
end

local function turbine_readings(uplink: Handle, rotor: Handle, status: turbine_service.Status?): { Reading }
    local out: { Reading } = {}
    local refused = telemetry.refused(uplink, rotor)
    if refused then
        out[#out + 1] = { keyed = { reference = { pack = UI .. "turbine.refused" }, args = {} } }
    end
    if status == nil then
        if not refused then
            out[#out + 1] = { keyed = { reference = { pack = UI .. "turbine.waiting" }, args = {} } }
        end
        return out
    end
    local running = if status.active then "turbine.running" else "turbine.stopped"
    append_reference(out, "turbine.state", "state", if status.connected then running else "turbine.disconnected")
    out[#out + 1] = numeric_reading("turbine.rpm", status.rpm, "rpm")
    out[#out + 1] = numeric_reading("turbine.output", status.power_w, "W")
    out[#out + 1] = numeric_reading("turbine.integrity", status.integrity, "%")
    out[#out + 1] = numeric_reading("turbine.intake", status.intake * 100, "%")
    out[#out + 1] = numeric_reading("turbine.temperature", status.intake_k, "K")
    out[#out + 1] = numeric_reading("turbine.rated_speed", status.max_rpm, "rpm")
    out[#out + 1] = numeric_reading("turbine.rated_temperature", status.max_temperature_k, "K")
    return out
end

-- Return only controls supported by one fresh, connected turbine reading.
function power.turbine_operations(status: turbine_service.Status): { Operation }
    local out: { Operation } = {}
    if not status.connected then
        return out
    end
    if status.active then
        out[#out + 1] = { id = "turbine.stop", label = label("operation.turbine.stop") }
    else
        out[#out + 1] = { id = "turbine.start", label = label("operation.turbine.start") }
    end
    if status.intake < 1 then
        out[#out + 1] = { id = "turbine.increase", label = label("operation.turbine.increase") }
    end
    if status.intake > 0.01 then
        out[#out + 1] = { id = "turbine.decrease", label = label("operation.turbine.decrease") }
    end
    return out
end

-- Return fresh measurements for one live focus.
function power.detail(
    target: Handle,
    link: LinkState,
    uplink: Handle,
    uplink_link: LinkState
): ({ Reading }, { Operation })
    local out: { Reading } = {}
    if not target.alive or not link_online(link) then
        return out, {}
    end
    if target.prototype == "steam_core" then
        local status = telemetry.read(uplink, target, true, uplink_link, link)
        local operations = if status ~= nil then power.turbine_operations(status) else {}
        return turbine_readings(uplink, target, status), operations
    elseif target.prototype ~= "apn" then
        return out, {}
    end

    local store = sim.flow.store(target)
    if store == nil then
        return out, {}
    end
    local operations: { Operation } = {}
    if store.unlimited then
        append_reference(out, "reading.power.charge", "state", "value.unlimited")
    elseif finite(store.level) then
        out[#out + 1] = numeric_reading("reading.power.charge", 100 * store.level, "%")
    end

    local master = store.master
    if master ~= nil then
        append_reference(
            out,
            "reading.power.master",
            "state",
            if master then "value.on" else "value.off"
        )
    end

    local is_tripped = tripped(target)
    if is_tripped ~= nil then
        append_reference(
            out,
            "reading.power.tripped",
            "state",
            if is_tripped then "value.tripped" else "value.clear"
        )
    end
    if is_tripped == false then
        if store.master == true then
            operations[#operations + 1] = {
                id = "power.open",
                label = label("operation.power.open"),
            }
        elseif store.master == false then
            operations[#operations + 1] = {
                id = "power.close",
                label = label("operation.power.close"),
            }
        end
    end

    local battery_state = if store.unlimited then "value.unlimited"
        elseif store.on_reserve then "value.reserve"
        elseif store.charging == "charging" then "value.charging"
        elseif store.charging == "full" then "value.full"
        else "value.standby"
    append_reference(out, "reading.power.battery", "state", battery_state)
    return out, operations
end

-- Apply only an explicit breaker target after re-reading its live master and trip state.
function power.operate(target: Handle, link: LinkState, op: string): boolean
    if not target.alive or target.prototype ~= "apn" or not link_online(link) then
        return false
    end
    local store = sim.flow.store(target)
    if store == nil or tripped(target) ~= false then
        return false
    end
    local desired = if op == "power.open" then false elseif op == "power.close" then true else nil
    if desired == nil or store.master == nil or store.master == desired then
        return false
    end
    return sim.property.set({
        subject = target,
        values = { ["gates.master"] = desired },
        remote = true,
    }) == nil
end

return power
