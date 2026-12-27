-- The panel and dispatcher derive the same desired-state IDs from live, declared options.
local atmos = require("@lib/station_ai/atmos")
local pipe_panel = require("@lib/pipe_panel")
local ui_label = require("@lib/ui_label")

local pipe_choices = {}

local UI = "lunatic/tfs:ui.station_ai."
local FIELDS = { "service", "filter" }
type Rows = { [string]: pipe_panel.RemoteRow }
type Value = { plain: string } | { ref: { pack: string } }

local function label(key: string, value: Value): atmos.Reading
    return {
        keyed = {
            reference = { pack = UI .. key },
            args = { { name = "value", value = value } },
        },
    }
end

local SERVICE_AREAS: { [string]: string } = {
    ["1"] = "value.service.1", ["5"] = "value.service.5", ["9"] = "value.service.9",
}

local function service_area(key: string): Value
    local area = SERVICE_AREAS[key]
    if area ~= nil then
        return { ref = { pack = UI .. area } }
    end
    return { plain = key }
end

local function option_name(row: pipe_panel.RemoteRow, index: number, fallback: string): string
    local name = if row.names ~= nil then row.names[index] else nil
    return if name ~= nil and name ~= "" then name else fallback
end

-- Only keys from the property's own option list can become commands.
local function offered(field: string, row: pipe_panel.RemoteRow, key: string): (string?, string?)
    if pipe_panel.remote_kind(field) ~= "choice" or not string.match(key, "^[a-z0-9_%-]+$") then
        return nil, nil
    end
    local value = row.value
    if field == "service" and type(value) == "string" and value ~= key then
        return "pipe.service." .. key, "operation.pipe.service.set"
    elseif field == "filter" and type(value) == "table" then
        if table.find(value, key) ~= nil then
            return "pipe.filter.remove." .. key, "operation.pipe.filter.remove"
        elseif #value < pipe_panel.MAX_FILTER_SUBSTANCES then
            return "pipe.filter.add." .. key, "operation.pipe.filter.add"
        end
    end
    return nil, nil
end

function pipe_choices.inspect(readings: { atmos.Reading }, operations: { atmos.Operation }, rows: Rows): ()
    for _, field in FIELDS do
        local row = rows[field]
        if row == nil then
            continue
        end
        local value = row.value
        if field == "service" and type(value) == "string" then
            readings[#readings + 1] = label("reading.pipe.service", service_area(value))
        elseif field == "filter" and type(value) == "table" then
            readings[#readings + 1] = label("reading.pipe.filter_count", { plain = tostring(#value) })
        end
        if row.options == nil then
            continue
        end
        local names: { string } = {}
        for index, key in row.options do
            local name = option_name(row, index, key)
            if field == "filter" and type(value) == "table" and table.find(value, key) ~= nil then
                names[#names + 1] = name
            end
            local id, caption = offered(field, row, key)
            if id ~= nil and caption ~= nil then
                local choice: Value = if field == "service" then service_area(key) else { plain = name }
                local action = ui_label.pack(UI .. caption)
                action.keyed.args = { { name = "value", value = choice } }
                operations[#operations + 1] = { id = id, label = action }
            end
        end
        if #names > 0 then
            readings[#readings + 1] = label("reading.pipe.filter_names", { plain = table.concat(names, ", ") })
        end
    end
end

function pipe_choices.operate(target: Handle, op: string): boolean
    local service_key = string.match(op, "^pipe%.service%.([a-z0-9_%-]+)$")
    if service_key ~= nil then
        local wrote, changed = pipe_panel.write_remote(target, "remote_choice", "service", service_key)
        return wrote and changed
    end

    local filter_action, filter_key = string.match(op, "^pipe%.filter%.([a-z]+)%.([a-z0-9_%-]+)$")
    if (filter_action ~= "add" and filter_action ~= "remove") or filter_key == nil then
        return false
    end
    local wrote, changed = pipe_panel.set_remote_filter(target, filter_key, filter_action == "add")
    return wrote and changed
end

return pipe_choices
