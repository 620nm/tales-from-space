-- Same-tree APN diagnostics from live power state. Turbine nodes report link
-- status only because their structured readout has no station-AI subscription.
local atmos = require("@lib/station_ai/atmos")
local ui_label = require("@lib/ui_label")

local power = {}

type Reading = atmos.Reading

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

-- Reads live APN power state. Turbine details need an addressed service reply.
function power.detail(target: Handle, link: LinkState): { Reading }
    local out: { Reading } = {}
    if not target.alive or not link_online(link) or target.prototype ~= "apn" then
        return out
    end

    local store = sim.flow.store(target)
    if store == nil then
        return out
    end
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

    local battery_state = if store.unlimited then "value.unlimited"
        elseif store.on_reserve then "value.reserve"
        elseif store.charging == "charging" then "value.charging"
        elseif store.charging == "full" then "value.full"
        else "value.standby"
    append_reference(out, "reading.power.battery", "state", battery_state)
    return out
end

return power
