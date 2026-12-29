-- Read-only diagnostics for live same-tree network services and rack share choices.
local atmos = require("@lib/station_ai/atmos")
local device_link = require("@lib/device_link")
local light_flags = require("@lib/light_flags")
local radio = require("@lib/radio")
local server_rack = require("@lib/research/server_rack")
local ui_label = require("@lib/ui_label")

local services = {}

local UI = "lunatic/tfs:ui.station_ai."

type DeviceKind = "transceiver" | "fax" | "laptop" | "research_server_rack"
type FaxSupply = "paper" | "toner"
export type HandAction = "apply" | "lift_bin"
export type Operation = atmos.Operation
-- The array carries zero-based `active_hand` metadata; hand row slots use that index.
type PilotInventory = { InventoryItem } & { active_hand: number }
export type Condition = "healthy" | "alert" | { instruction: ui_label.PackLabel }

local RACK_SHARE_STEPS: { number } = table.freeze({ 0, 50, 100 })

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
    elseif prototype == "research_server_rack" then
        return "research_server_rack"
    end
    return nil
end

local function online(link: LinkState): boolean
    return link.state == "online" and not link.suspended and link.mac ~= ""
end

local function encryption_sockets(target: Handle): (number, boolean)
    local socket_count = 0
    local recognized_key = false
    local components = target.components
    if components ~= nil then
        for _, component in components do
            if component.kind == "encryption" then
                socket_count += 1
                if radio.key_for[component.item] ~= nil then
                    recognized_key = true
                end
            end
        end
    end
    return socket_count, recognized_key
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

local function held_hands(pilot: Handle): (Handle?, Handle?)
    local rows = sim.inventory(pilot, { nested = false }) :: PilotInventory
    local active_slot = rows.active_hand
    if active_slot ~= 0 and active_slot ~= 1 then
        return nil, nil
    end
    local other_slot = 1 - active_slot
    local active: Handle? = nil
    local other: Handle? = nil
    for i = 1, #rows do
        local row = rows[i]
        local location = row.location
        if location.kind == "hand" then
            if location.slot == active_slot then
                active = row.item
            elseif location.slot == other_slot then
                other = row.item
            end
        end
    end
    return active, other
end

local function item_is(item: Handle?, prototype: string): boolean
    return item ~= nil and (item.base or item.prototype) == prototype
end

local function fax_supply_ready(item: Handle?, supply: FaxSupply): boolean
    if item == nil then
        return false
    elseif supply == "paper" then
        if not item_is(item, "paper_bin") then
            return false
        end
        local paper = fax_stock(item)
        return paper > 0
    elseif item.prototype == "toner_cartridge" then
        local _, toner = fax_stock(item)
        return toner > 0
    end
    return false
end

local function light_supply(item: Handle?): string?
    if item == nil then
        return nil
    elseif item.prototype == "light_replacer" and (item.uses or 0) > 0 then
        return "replacer"
    elseif item.prototype == "light_tube" then
        return "tube"
    end
    return nil
end

local function common_key(item: Handle?): boolean
    if item == nil then
        return false
    end
    local prototype = item.prototype
    return prototype ~= nil and radio.key_for[prototype] == radio.channels.common
end

local function has_blank_encryption_key(target: Handle): boolean
    local components = target.components
    if components == nil then
        return false
    end
    for _, component in components do
        if component.kind == "encryption" and component.item == "encryption_key" then
            return true
        end
    end
    return false
end

-- Returns the current repair instruction and an active-hand action when available.
function services.pilot_instruction(
    target: Handle,
    link: LinkState,
    pilot: Handle
): (ui_label.PackLabel?, HandAction?)
    if not online(link) or not pilot.alive or not target.alive then
        return nil, nil
    end
    local kind = device_kind(target, link)
    if kind == "transceiver" then
        if
            radio.keyed_words(target) ~= nil
            or device_link.locked(target)
            or not has_blank_encryption_key(target)
        then
            return nil, nil
        end
        local active, other = held_hands(pilot)
        if common_key(active) then
            return label("repair.apply_key"), "apply"
        elseif common_key(other) then
            return label("repair.select_key"), nil
        end
        return nil, nil
    elseif kind == "fax" then
        if not sim.is_powered(target) then
            return nil, nil
        end
        local paper, toner = fax_stock(target)
        local missing_paper, missing_toner = paper < 1, toner < 1
        if not missing_paper and not missing_toner then
            return nil, nil
        end

        local active, other = held_hands(pilot)
        if missing_paper and fax_supply_ready(active, "paper") then
            return label("repair.apply_paper"), "apply"
        elseif missing_toner and fax_supply_ready(active, "toner") then
            return label("repair.apply_toner"), "apply"
        elseif missing_paper and fax_supply_ready(other, "paper") then
            return label("repair.select_paper"), nil
        elseif missing_toner and fax_supply_ready(other, "toner") then
            return label("repair.select_toner"), nil
        elseif missing_paper and (item_is(active, "paper") or item_is(other, "paper")) then
            return label("repair.loose_sheet"), if active == nil then "lift_bin" else nil
        elseif missing_paper and (item_is(active, "paper_bin") or item_is(other, "paper_bin")) then
            return label("repair.empty_bin"), if active == nil then "lift_bin" else nil
        end
        if missing_paper and active == nil then
            return nil, "lift_bin"
        end
        return nil, nil
    elseif kind ~= nil then
        return nil, nil
    end

    if sim.tag.has({ entity = target, tag = light_flags.TAG }) and light_flags.socket_of(target) ~= "ok" then
        local active, other = held_hands(pilot)
        local primary = light_supply(active)
        if primary ~= nil then
            return label("repair.apply_" .. primary), "apply"
        end
        local spare = light_supply(other)
        if spare ~= nil then
            return label("repair.select_" .. spare), nil
        end
    end
    return nil, nil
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
function services.status(
    target: Handle,
    link: LinkState
): (ui_label.PackLabel?, Condition, number?)
    local kind = device_kind(target, link)
    if kind == nil then
        return nil, "healthy", nil
    elseif not online(link) then
        return label("device.offline"), "alert", nil
    elseif kind == "transceiver" then
        if not sim.is_powered(target) then
            return label("transceiver.unpowered"), "alert", nil
        end
        local socket_count, recognized_key = encryption_sockets(target)
        if not recognized_key then
            return label("transceiver.unkeyed"), { instruction = label("repair.fit_key") }, socket_count
        end
        return label("transceiver.ready"), "healthy", socket_count
    elseif kind == "fax" then
        if not sim.is_powered(target) then
            return label("fax.unpowered"), "alert", nil
        end
        local paper, toner = fax_stock(target)
        if paper < 1 or toner < 1 then
            local instruction = if paper < 1 and toner < 1 then "repair.both"
                elseif paper < 1 then "repair.paper"
                else "repair.toner"
            return label("fax.out_of_stock"), { instruction = label(instruction) }, nil
        end
        return label("fax.supplied"), "healthy", nil
    elseif kind == "research_server_rack" then
        return label("device.online"), "healthy", nil
    end
    local state = target.state
    if state == "closed" then
        return label("laptop.closed"), "healthy", nil
    elseif state == "off" then
        return label("laptop.unpowered"), "alert", nil
    end
    return label("laptop.ready"), "healthy", nil
end

-- Returns bounded power, readiness, socket and stock readings for one live device.
function services.detail(
    target: Handle,
    link: LinkState,
    powered_transceiver_sockets: number?
): { atmos.Reading }
    local out: { atmos.Reading } = {}
    local kind = device_kind(target, link)
    if kind == nil or not online(link) then
        return out
    elseif kind == "transceiver" then
        local powered = powered_transceiver_sockets ~= nil or sim.is_powered(target)
        local socket_count = if powered_transceiver_sockets ~= nil
            then powered_transceiver_sockets
            else encryption_sockets(target)
        append_reference(
            out,
            "reading.transceiver.power",
            "state",
            if powered then "value.powered" else "value.unpowered"
        )
        append_number(out, "reading.transceiver.key_sockets", "count", socket_count)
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
    elseif kind == "research_server_rack" then
        local occupied = 0
        for _, entry in server_rack.bay_summaries(target) do
            if entry.occupied then
                occupied += 1
            end
        end
        out[#out + 1] = {
            keyed = {
                reference = { pack = "lunatic/tfs:research.rack.examine_bays" },
                args = {
                    { name = "occupied", value = { plain = tostring(occupied) } },
                    { name = "total", value = { plain = tostring(server_rack.BAY_COUNT) } },
                },
            },
        }
    else
        local state = target.state
        local value = if state == "closed" then "value.closed"
            elseif state == "on" then "value.powered"
            else "value.unpowered"
        append_reference(out, "reading.laptop.state", "state", value)
    end
    return out
end

-- Return bounded AI share operations for occupied bays on a live `research_server_rack`.
function services.rack_operations(target: Handle, link: LinkState): { Operation }
    local out: { Operation } = {}
    if not target.alive or (target.base or target.prototype) ~= "research_server_rack" or not online(link) then
        return out
    end
    for _, entry in server_rack.bay_summaries(target) do
        if entry.occupied then
            for _, pct in RACK_SHARE_STEPS do
                if entry.ai_share ~= pct then
                    local action = ui_label.pack("lunatic/tfs:module.server_rack.percent_value")
                    action.keyed.args = { { name = "percent", value = { plain = tostring(pct) } } }
                    out[#out + 1] = {
                        id = "rack.share." .. tostring(entry.bay) .. "." .. tostring(pct),
                        label = action,
                    }
                end
            end
        end
    end
    return out
end

return services
