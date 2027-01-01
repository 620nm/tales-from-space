-- What an air alarm's window shows and which acts it offers. The rows are data
-- for `ui/`; every sentence is a catalog key.
--
-- A view holds at most 1024 values, each table and each scalar one (the
-- engine's docs/pack-ui/server.md), and one that holds more never opens. So a
-- label that takes no argument is its bare key, a number goes out as a number,
-- and every list here is bounded: tests/atmos/environment/air_alarm_test.luau
-- counts the fullest window there can be.
local limits = require("@lib/atmos/air_alarm_limits")
local modes = require("@lib/atmos/air_alarm_modes")
local pipe_panel = require("@lib/pipe_panel")
local readings = require("@lib/atmos/air_alarm_readings")

local air_alarm_panel = {}

-- What the window shows of one alarm at one moment.
export type PanelFacts = {
    locked: boolean,
    online: boolean,
    mode: modes.AlarmModeId,
    danger: limits.AlertLevel,
    preset: limits.LimitPreset,
    manual_alarm: boolean,
    emagged: boolean,
    program_faulted: boolean,
    area: string?,
    overrides: limits.LimitOverrides,
    -- The alarm's own tile; nil without power.
    detail: readings.TileDetail?,
    samples: { readings.Sample },
}

-- A catalog quantity's unit, as the engine's docs/localization spells it.
type WireDimension = { read [string]: { read [string]: string } }
type LabelArg = { [string]: any }
-- A bare catalog key, or a label with arguments or plain text.
type PanelLabel = string | { [string]: any }
type PanelRow = { [string]: any }

local LABEL = "lunatic/tfs:ui.air_alarm."
-- The rows of failing fixtures a window lists at most, worst first.
local MAX_SOURCES = 8
-- The gases a window lists at most; `more_gases` counts the rest.
local MAX_GASES = 8
local MAX_INPUT_BYTES = 48

local KPA: WireDimension = { pressure_pa = { policy = "kpa_anchored" } }
local KELVIN: WireDimension = { temperature_k = { mode = "kelvin" } }
local CELSIUS: WireDimension = { temperature_k = { mode = "celsius" } }
table.freeze(KPA)
table.freeze(KELVIN)
table.freeze(CELSIUS)

local PRESETS: { limits.LimitPreset } =
    table.freeze({ "standard", "cold_room", "kitchen", "no_checks" } :: { limits.LimitPreset })

local ALERT_TONES: { [limits.AlertLevel]: string } =
    { none = "on", warning = "idle", hazard = "off" }
table.freeze(ALERT_TONES)

local function word(key: string): PanelLabel
    return LABEL .. key
end

local function filled(key: string, args: { LabelArg }): PanelLabel
    return { keyed = { reference = { pack = LABEL .. key }, args = args } }
end

local function quantity(
    name: string,
    value: number,
    dimension: WireDimension,
    places: number
): LabelArg
    return {
        name = name,
        value = {
            quantity = {
                value = value,
                dimension = dimension,
                precision = { fixed = places },
                sign = "ascii",
                grouping = "never",
            },
        },
    }
end

local NAMED_GASES: { [string]: boolean } = {}
for _, gas in {
    "o2",
    "n2",
    "co2",
    "plasma",
    "tritium",
    "hydrogen",
    "n2o",
    "water",
    "ammonia",
    "chlorine",
    "fluorine",
    "hcn",
    "uf6",
    "bromine",
    "ethanol",
    "iodine",
    "methane",
    "ethane",
} do
    NAMED_GASES[gas] = true
end
table.freeze(NAMED_GASES)

local function metric_label(metric: string): PanelLabel
    if metric == "pressure" or metric == "temperature" then
        return word("metric." .. metric)
    elseif NAMED_GASES[metric] then
        return word("gas." .. metric)
    end
    return { plain = metric }
end

-- The four lines every window leads with.
local function readouts(facts: PanelFacts): { PanelRow }
    local mode = modes.MODE_BY_ID[facts.mode]
    local out: { PanelRow } = {}
    local function add(label: PanelLabel, value: PanelLabel, tone: string): ()
        out[#out + 1] = { label = label, value = value, tone = tone }
    end
    add(word("label.alert"), word("alert." .. facts.danger), ALERT_TONES[facts.danger])
    add(word("label.mode"), mode.label_key, if mode.danger then "off" else "on")
    local detail = facts.detail
    if detail == nil then
        add(word("metric.pressure"), word("value.offline"), "off")
        add(word("metric.temperature"), word("value.offline"), "off")
        return out
    end
    add(
        word("metric.pressure"),
        filled("value.kpa", { quantity("value", detail.pressure_kpa * 1000, KPA, 1) }),
        ALERT_TONES[detail.pressure_alert]
    )
    add(
        word("metric.temperature"),
        filled("value.temp", {
            quantity("kelvin", detail.temp_k, KELVIN, 1),
            quantity("celsius", detail.temp_k, CELSIUS, 1),
        }),
        ALERT_TONES[detail.temp_alert]
    )
    return out
end

-- The gases on the alarm's own tile, those that alert first and then the
-- largest share, and how many the list has no room for. The page formats the
-- numbers: two formatted quantities would cost six times as many values.
local function gases(detail: readings.TileDetail): ({ PanelRow }, number?)
    local sorted = table.clone(detail.gases)
    table.sort(sorted, function(a: readings.GasDetail, b: readings.GasDetail): boolean
        if a.alert ~= b.alert then
            return a.alert == "hazard" or b.alert == "none"
        elseif a.share ~= b.share then
            return a.share > b.share
        end
        return a.key < b.key
    end)
    local out: { PanelRow } = {}
    for index = 1, math.min(#sorted, MAX_GASES) do
        local gas = sorted[index]
        out[index] = {
            label = metric_label(gas.key),
            kpa = gas.partial_kpa,
            share = gas.share,
            tone = ALERT_TONES[gas.alert],
        }
    end
    return out, if #sorted > MAX_GASES then #sorted - MAX_GASES else nil
end

-- The fixtures whose tile reads badly, the hazards first.
local function sources(samples: { readings.Sample }): { PanelRow }
    local out: { PanelRow } = {}
    for _, level in { "hazard", "warning" } :: { readings.StandingLevel } do
        for _, sample in samples do
            local causes = sample.judgment.causes
            if #out < MAX_SOURCES and readings.danger(causes) == level then
                local named: { PanelLabel } = {}
                for _, cause in readings.CAUSES do
                    if causes[cause] ~= nil then
                        named[#named + 1] = word("cause." .. cause)
                    end
                end
                out[#out + 1] = {
                    address = sample.mac,
                    name = sample.entity.name or sample.class,
                    level = level,
                    tone = ALERT_TONES[level],
                    causes = named,
                    kpa = sample.pressure_kpa,
                    kelvin = sample.temp_k,
                }
            end
        end
    end
    return out
end

-- One metric as four sliders, in `limits.BOUNDS` order. A bound that is off
-- carries the `value` it starts from when it is switched on. `stock` is there
-- only where the preset has a number and this bound no longer stands on it.
local function limit_row(metric: string, facts: PanelFacts): PanelRow
    local range = limits.scale_of(metric)
    local base = limits.stock(metric, facts.preset)
    local now = facts.overrides[metric] or base
    local bounds: { PanelRow } = {}
    local low = range.min
    for index, name in limits.BOUNDS do
        local stock = limits.bound_of(base, name)
        local value = if now == base then stock else limits.bound_of(now, name)
        local on = value ~= limits.NO_LIMIT
        if on then
            low = math.max(low, value)
        else
            local high = range.max
            for other = index + 1, #limits.BOUNDS do
                local neighbor = limits.bound_of(now, limits.BOUNDS[other])
                if neighbor ~= limits.NO_LIMIT then
                    high = math.min(high, neighbor)
                end
            end
            local start = if stock ~= limits.NO_LIMIT
                then stock
                elseif index <= 2 then low
                else high
            value = math.max(low, math.min(high, start))
        end
        bounds[index] = {
            on = on,
            value = value,
            stock = if stock ~= limits.NO_LIMIT and (stock ~= value or not on) then stock else nil,
        }
    end
    local bookmarks: { PanelRow } = {}
    for index, mark in range.bookmarks do
        bookmarks[index] = { value = mark.value, label = mark.label }
    end
    return {
        metric = metric,
        label = metric_label(metric),
        unit = range.unit,
        min = range.min,
        max = range.max,
        step = range.step,
        decimals = range.decimals,
        changed = facts.overrides[metric] ~= nil,
        bookmarks = bookmarks,
        bounds = bounds,
    }
end

-- The view and the acts for `facts`. A locked alarm shows what it reads and
-- offers nothing.
function air_alarm_panel.build(facts: PanelFacts): (PanelRow, { [string]: number })
    local view: PanelRow = {
        kind = "air_alarm",
        locked = facts.locked,
        online = facts.online,
        mode = facts.mode,
        danger = facts.danger,
        preset = facts.preset,
        preset_label = word("preset." .. facts.preset),
        manual_alarm = facts.manual_alarm,
        program_faulted = facts.program_faulted,
        area = facts.area,
        readouts = readouts(facts),
        sources = sources(facts.samples),
    }
    local detail = facts.detail
    if detail ~= nil then
        view.gases, view.more_gases = gases(detail)
    end
    if facts.locked then
        return view, {}
    end

    local rows: { PanelRow } = {}
    for _, metric in limits.metrics(facts.overrides) do
        rows[#rows + 1] = limit_row(metric, facts)
    end
    view.limits = rows
    -- Said once and not on every slider.
    local bound_labels: { [string]: PanelLabel } = {}
    for _, bound in limits.BOUNDS do
        bound_labels[bound] = word("bound." .. bound)
    end
    view.bound_labels = bound_labels

    local acts = table.clone(pipe_panel.REMOTE_ACTIONS)
    local buttons: { PanelRow } = {}
    local function button(key: string, label: PanelLabel): ()
        acts[key] = 0
        buttons[#buttons + 1] = { key = key, label = label }
    end
    local function input(key: string): ()
        acts[key] = MAX_INPUT_BYTES
        buttons[#buttons + 1] = {
            key = key,
            label = word("action." .. key),
            input_label = word("input." .. key),
            max_length = MAX_INPUT_BYTES,
        }
    end
    for _, mode in modes.MODES do
        if not mode.emag or facts.emagged then
            button(mode.action_key, mode.label_key)
        end
    end
    button("alarm_trigger", word("action.trigger_alarm"))
    button("alarm_reset", word("action.reset_alarm"))
    for _, preset in PRESETS do
        button("preset_" .. preset, word("preset." .. preset))
    end
    input("set_threshold")
    input("reset_threshold")
    view.actions = buttons
    return view, acts
end

return air_alarm_panel
