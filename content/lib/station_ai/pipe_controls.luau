-- Same-tree pipe readouts and bounded controls through the pipe-panel policy.
local pipe_panel = require("@lib/pipe_panel")
local atmos = require("@lib/station_ai/atmos")
local ui_label = require("@lib/ui_label")

local pipe_controls = {}

export type Reading = atmos.Reading
export type Operation = atmos.Operation

type MetricSpec = {
    reading: string,
    unit: string,
    step: number?,
}

local UI = "lunatic/tfs:ui.station_ai."
local METRICS: { [string]: MetricSpec } = {
    rate_lps = { reading = "reading.pipe.flow_rate", unit = "L/s", step = 10 },
    floor_kpa = { reading = "reading.pipe.floor_pressure", unit = "kPa", step = 5 },
    target_kpa = { reading = "reading.pipe.target_pressure", unit = "kPa", step = 5 },
    release_below_kpa = { reading = "reading.pipe.release_pressure", unit = "kPa", step = 5 },
    siphon_above_kpa = { reading = "reading.pipe.siphon_pressure", unit = "kPa", step = 5 },
    ratio = { reading = "reading.pipe.ratio", unit = "×", step = 0.05 },
    target_k = { reading = "reading.pipe.target_temperature", unit = "K", step = 5 },
    line_kpa = { reading = "reading.pipe.line_pressure", unit = "kPa" },
    line_limit_kpa = { reading = "reading.pipe.line_limit", unit = "kPa" },
    tile_kpa = { reading = "reading.pipe.tile_pressure", unit = "kPa" },
    in_kpa = { reading = "reading.pipe.input_pressure", unit = "kPa" },
    out_kpa = { reading = "reading.pipe.output_pressure", unit = "kPa" },
    side_kpa = { reading = "reading.pipe.side_pressure", unit = "kPa" },
    in_k = { reading = "reading.pipe.input_temperature", unit = "K" },
    out_k = { reading = "reading.pipe.output_temperature", unit = "K" },
}

local BOOLEAN_READINGS: { [string]: string } = {
    on = "reading.pipe.enabled", whole_air = "reading.pipe.whole_air", inverted = "reading.pipe.inverted",
    powered = "reading.pipe.powered", blocked = "reading.pipe.blocked",
}
local TOGGLE_LABELS: { [string]: string } = {
    on = "operation.pipe.toggle.on", whole_air = "operation.pipe.toggle.whole_air", inverted = "operation.pipe.toggle.inverted",
}

local function label(key: string): ui_label.PackLabel
    return ui_label.pack(UI .. key)
end

local function append_operation(out: { Operation }, id: string, key: string): ()
    out[#out + 1] = { id = id, label = label(key) }
end

local function finite_number(value: any): boolean
    return type(value) == "number"
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
end

local function numeric_reading(key: string, value: number, unit: string): Reading
    return {
        keyed = {
            reference = { pack = UI .. key },
            args = { { name = "value", value = { plain = tostring(value) } }, { name = "unit", value = { plain = unit } } },
        },
    }
end

local function boolean_reading(key: string, value: boolean): Reading
    local value_key = if value then "value.yes" else "value.no"
    return {
        keyed = {
            reference = { pack = UI .. key },
            args = { { name = "value", value = { ref = { pack = UI .. value_key } } } },
        },
    }
end

local function plain_reading(key: string, value: string): Reading
    return {
        keyed = {
            reference = { pack = UI .. key },
            args = { { name = "value", value = { plain = value } } },
        },
    }
end

local function atmospheric_duplicate(field: string, atmospheric: boolean): boolean
    return atmospheric
        and (
            field == "on"
            or field == "target_kpa"
            or field == "release_below_kpa"
            or field == "siphon_above_kpa"
        )
end

local function append_reading(out: { Reading }, field: string, row: pipe_panel.RemoteRow): ()
    local metric = METRICS[field]
    if metric ~= nil and finite_number(row.value) then
        out[#out + 1] = numeric_reading(metric.reading, row.value :: number, metric.unit)
    elseif BOOLEAN_READINGS[field] ~= nil and type(row.value) == "boolean" then
        out[#out + 1] = boolean_reading(BOOLEAN_READINGS[field], row.value)
    elseif field == "service" and type(row.value) == "string" then
        out[#out + 1] = plain_reading("reading.pipe.service", row.value)
    elseif field == "filter" and type(row.value) == "table" then
        out[#out + 1] = plain_reading("reading.pipe.filter_count", tostring(#row.value))
    end
end

local function append_controls(
    out: { Operation },
    field: string,
    row: pipe_panel.RemoteRow,
    atmospheric: boolean
): ()
    local kind = pipe_panel.remote_kind(field)
    if kind == "toggle" and type(row.value) == "boolean" then
        local key = TOGGLE_LABELS[field]
        if key ~= nil and not (field == "on" and atmospheric) then
            append_operation(out, "pipe.toggle." .. field, key)
        end
    elseif kind == "choice" and row.options ~= nil then
        if field == "service" and #row.options > 1 then
            append_operation(out, "pipe.next.service", "operation.pipe.service.next")
        elseif field == "filter" and #row.options > 0 then
            append_operation(out, "pipe.cycle.filter", "operation.pipe.filter.cycle")
        end
    elseif kind == "number" then
        local metric = METRICS[field]
        local minimum = row.min
        local maximum = row.max
        local value = row.value
        if
            metric ~= nil
            and metric.step ~= nil
            and type(value) == "number"
            and finite_number(value)
            and minimum ~= nil
            and maximum ~= nil
            and finite_number(minimum)
            and finite_number(maximum)
            and minimum < maximum
            and value >= minimum
            and value <= maximum
        then
            if value > minimum then
                append_operation(out, "pipe.down." .. field, "operation.pipe.lower." .. field)
            end
            if value < maximum then
                append_operation(out, "pipe.up." .. field, "operation.pipe.raise." .. field)
            end
        end
    end
end

local function next_service(row: pipe_panel.RemoteRow): string?
    if type(row.value) ~= "string" or row.options == nil or #row.options < 2 then
        return nil
    end
    for index, option in row.options do
        if option == row.value then
            local next_index = if index == #row.options then 1 else index + 1
            local next_option = row.options[next_index]
            return if next_option ~= row.value then next_option else nil
        end
    end
    return nil
end

local function next_filter(row: pipe_panel.RemoteRow): string?
    if type(row.value) ~= "table" or row.options == nil or #row.options == 0 then
        return nil
    end
    local first_selected: number?, last_selected: number? = nil, nil
    local selected_count, gap_after_selection, noncontiguous = 0, false, false
    for index, option in row.options do
        if table.find(row.value, option) ~= nil then
            if gap_after_selection then noncontiguous = true end
            first_selected = first_selected or index
            last_selected = index
            selected_count += 1
        elseif first_selected ~= nil then
            gap_after_selection = true
        end
    end

    for _, selected in row.value do
        if type(selected) ~= "string" or table.find(row.options, selected) == nil then return nil end
    end
    if selected_count >= pipe_panel.MAX_FILTER_SUBSTANCES or (not noncontiguous and last_selected == #row.options) then
        return if first_selected ~= nil then row.options[first_selected] else nil
    elseif noncontiguous or first_selected == nil then
        for _, option in row.options do
            if table.find(row.value, option) == nil then
                return option
            end
        end
    elseif last_selected ~= nil and last_selected < #row.options then
        return row.options[last_selected + 1]
    end
    return nil
end

-- Returns declared linked readings and compact, currently valid pipe actions.
function pipe_controls.inspect(target: Handle): ({ Reading }, { Operation })
    local readings: { Reading } = {}
    local operations: { Operation } = {}
    local rows = pipe_panel.remote_read(target)
    if rows == nil then
        return readings, operations
    end
    local atmospheric = sim.atmos.read(target) ~= nil
    for _, field in pipe_panel.LINKED_KEYS do
        local row = rows[field]
        if row ~= nil and not atmospheric_duplicate(field, atmospheric) then
            append_reading(readings, field, row)
        end
        if row ~= nil then
            append_controls(operations, field, row, atmospheric)
        end
    end
    return readings, operations
end

-- Applies one currently supported pipe action after fresh remote validation.
function pipe_controls.operate(target: Handle, op: string): boolean
    if not target.alive then
        return false
    end
    local rows = pipe_panel.remote_read(target)
    if rows == nil then
        return false
    end
    local toggle_field = string.match(op, "^pipe%.toggle%.([a-z_]+)$")
    if toggle_field ~= nil then
        if pipe_panel.remote_kind(toggle_field) ~= "toggle" then
            return false
        end
        if toggle_field == "on" and sim.atmos.read(target) ~= nil then
            return false
        end
        local row = rows[toggle_field]
        if row == nil or type(row.value) ~= "boolean" then
            return false
        end
        local wrote = pipe_panel.write_remote(target, "remote_toggle", toggle_field, nil)
        return wrote
    end

    local choice_field = if op == "pipe.next.service" then "service" elseif op == "pipe.cycle.filter" then "filter" else nil
    if choice_field ~= nil then
        local row = rows[choice_field]
        local choice = if row == nil then nil elseif choice_field == "service" then next_service(row) else next_filter(row)
        if choice == nil then return false end
        local wrote = pipe_panel.write_remote(target, "remote_choice", choice_field, choice)
        return wrote
    end

    local direction, field = string.match(op, "^pipe%.([a-z]+)%.([a-z_]+)$")
    if (direction ~= "up" and direction ~= "down") or field == nil then
        return false
    end
    if pipe_panel.remote_kind(field) ~= "number" then
        return false
    end
    local row = rows[field]
    local metric = METRICS[field]
    if row == nil or metric == nil or metric.step == nil then
        return false
    end
    local current = row.value
    local minimum = row.min
    local maximum = row.max
    if
        type(current) ~= "number"
        or not finite_number(current)
        or minimum == nil
        or maximum == nil
        or not finite_number(minimum)
        or not finite_number(maximum)
    then
        return false
    end
    local next_value = current
    if direction == "up" then
        if current >= maximum then return false end
        next_value = if current + metric.step > maximum then maximum else current + metric.step
    else
        if current <= minimum then return false end
        next_value = if current - metric.step < minimum then minimum else current - metric.step
    end
    local wrote = pipe_panel.write_remote(target, "remote_set", field, tostring(next_value))
    return wrote
end

return pipe_controls
