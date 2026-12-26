-- Read-only diagnostics for live same-tree network services.
local atmos = require("@lib/station_ai/atmos")
local radio = require("@lib/radio")
local ui_label = require("@lib/ui_label")

local services = {}

local UI = "lunatic/tfs:ui.station_ai."

type DeviceKind = "transceiver" | "fax" | "laptop"
export type Condition = "healthy" | "alert" | { instruction: ui_label.PackLabel }

local function label(key: string): ui_label.PackLabel
    return ui_label.pack(UI .. key)
end

local function device_kind(target: Handle, link: LinkState): DeviceKind?
    if not target.alive then
        return nil
    end
    if link.class == "fax" then
        return "fax"
    end
    local prototype = target.base or target.prototype
    if prototype == "transceiver" then
        return "transceiver"
    elseif prototype == "fax" then
        return "fax"
    elseif prototype == "laptop" then
        return "laptop"
    end
    return nil
end

local function online(link: LinkState): boolean
    return link.state == "online" and not link.suspended and link.mac ~= ""
end

local function encryption_sockets(target: Handle): number
    local count = 0
    local components = target.components
    if components ~= nil then
        for _, component in components do
            if component.kind == "encryption" then
                count += 1
            end
        end
    end
    return count
end

local function fax_stock(target: Handle): (number, number)
    local paper, toner = 0, 0
    for _, row in sim.resources.read(target) do
        if row.id == "paper" then
            paper = row.current
        elseif row.id == "toner" then
            toner = row.current
        end
    end
    return paper, toner
end

local function append_reference(
    out: { atmos.Reading },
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

local function append_number(out: { atmos.Reading }, key: string, argument: string, value: number): ()
    out[#out + 1] = {
        keyed = {
            reference = { pack = UI .. key },
            args = { { name = argument, value = { plain = tostring(value) } } },
        },
    }
end

-- Returns a localized status and typed condition for supported addressed devices.
function services.status(target: Handle, link: LinkState): (ui_label.PackLabel?, Condition)
    local kind = device_kind(target, link)
    if kind == nil then
        return nil, "healthy"
    elseif not online(link) then
        return label("device.offline"), "alert"
    elseif kind == "transceiver" then
        if not sim.is_powered(target) then
            return label("transceiver.unpowered"), "alert"
        elseif radio.keyed_words(target) == nil then
            return label("transceiver.unkeyed"), { instruction = label("repair.fit_key") }
        end
        return label("transceiver.ready"), "healthy"
    elseif kind == "fax" then
        if not sim.is_powered(target) then
            return label("fax.unpowered"), "alert"
        end
        local paper, toner = fax_stock(target)
        if paper < 1 or toner < 1 then
            local instruction = if paper < 1 and toner < 1 then "repair.both"
                elseif paper < 1 then "repair.paper"
                else "repair.toner"
            return label("fax.out_of_stock"), { instruction = label(instruction) }
        end
        return label("fax.supplied"), "healthy"
    end
    local state = target.state
    if state == "closed" then
        return label("laptop.closed"), "healthy"
    elseif state == "off" then
        return label("laptop.unpowered"), "alert"
    end
    return label("laptop.ready"), "healthy"
end

-- Returns bounded power, readiness, socket and stock readings for one live device.
function services.detail(target: Handle, link: LinkState): { atmos.Reading }
    local out: { atmos.Reading } = {}
    local kind = device_kind(target, link)
    if kind == nil or not online(link) then
        return out
    elseif kind == "transceiver" then
        append_reference(
            out,
            "reading.transceiver.power",
            "state",
            if sim.is_powered(target) then "value.powered" else "value.unpowered"
        )
        append_number(out, "reading.transceiver.key_sockets", "count", encryption_sockets(target))
    elseif kind == "fax" then
        append_reference(
            out,
            "reading.fax.power",
            "state",
            if sim.is_powered(target) then "value.powered" else "value.unpowered"
        )
        local paper, toner = fax_stock(target)
        append_number(out, "reading.fax.paper", "count", paper)
        append_number(out, "reading.fax.toner", "count", toner)
    else
        local state = target.state
        local value = if state == "closed" then "value.closed"
            elseif state == "on" then "value.powered"
            else "value.unpowered"
        append_reference(out, "reading.laptop.state", "state", value)
    end
    return out
end

return services
