-- Runtime control for the air alarm: periodic & event-driven TLV evaluation,
-- wall-lamp state and ambient light sync, spoken hazard warnings on cooldown,
-- reach-proxy mode application over joined vents/scrubbers, panel view & acts,
-- and the room ceiling-light hazard relay (`lib/netmsg.luau`).
local device_link = require("@lib/device_link")
local netmsg = require("@lib/netmsg")
local pipe_panel = require("@lib/pipe_panel")
local policy = require("@lib/atmos/air_alarm_policy")
local ui_label = require("@lib/ui_label")

local air_alarm_control = {}

export type StatusRecord = {
    mode: policy.AlarmModeId,
    danger: policy.AlertLevel,
    preset: policy.TlvPreset,
    manual_alarm: boolean?,
    emagged: boolean?,
}

type AlarmFlagsRecord = {
    deadly: boolean?,
    unbreathable: boolean?,
    dirty: boolean?,
    warn_tick: number?,
}

type AlarmLightFace = "off" | "normal" | "warning" | "hazard"
type AlarmLightSpec = {
    read enabled: boolean,
    read color: string?,
    read range: number?,
    read power: number?,
}
type PressureDimension = { read pressure_pa: { read policy: "kpa_anchored" } }
type TemperatureDimension = { read temperature_k: { read mode: "kelvin" | "celsius" } }
type PercentRatioDimension = { read percent: { read input: "ratio" } }
type WireDimension = "plain_number" | PressureDimension | TemperatureDimension | PercentRatioDimension
type WirePrecision = { read fixed: number } | { read trim_fixed: number }
type WireQuantitySpec = {
    read value: number,
    read dimension: WireDimension,
    read precision: WirePrecision,
    read sign: "ascii",
    read grouping: "auto" | "never",
}
type LabelArg = { name: string, value: { plain: string } | { quantity: WireQuantitySpec } }
type KeyedUiLabel = { keyed: { reference: { pack: string }, args: { LabelArg } } }
type PlainUiLabel = { plain: string }
type AnyUiLabel = KeyedUiLabel | PlainUiLabel | ui_label.PackLabel

local NOUN = "air alarm"
local MEMBER = "machine"
local CLICK = "click"
local WARNING_BROADCAST_RADIUS = 7

local STATUS_FIELD = "lunatic/tfs:air_alarm_status"
local THRESHOLDS_FIELD = "lunatic/tfs:air_alarm_thresholds"
local ALARM_FLAGS_FIELD = "lunatic/tfs:alarm_flags"
local WATCH_TAG = "lunatic/tfs:air_alarm_watch"
local WATCH_SWEEP = "lunatic/tfs:air_alarm_sweep"
local BOOT_TIMER = "lunatic/tfs:air_alarm_boot"
local WARN_TIMER = "lunatic/tfs:air_alarm_warn"

local SWEEP_SECONDS = 1
local BOOT_DELAY_SECONDS = 0.1

air_alarm_control.STATUS_FIELD = STATUS_FIELD
air_alarm_control.THRESHOLDS_FIELD = THRESHOLDS_FIELD
air_alarm_control.ALARM_FLAGS_FIELD = ALARM_FLAGS_FIELD
air_alarm_control.WATCH_TAG = WATCH_TAG
air_alarm_control.WATCH_SWEEP = WATCH_SWEEP
air_alarm_control.BOOT_TIMER = BOOT_TIMER
air_alarm_control.WARN_TIMER = WARN_TIMER
air_alarm_control.SWEEP_SECONDS = SWEEP_SECONDS

-- The two ceiling-light flags this box relays, in deterministic order.
local BANDS: { string } = { "deadly", "unbreathable" }
table.freeze(BANDS)

local DECLINED_PROTOS: { [string]: boolean } = {
    crowbar = true,
    part_replacer = true,
    laptop = true,
}
table.freeze(DECLINED_PROTOS)

local function freeze_light(
    enabled: boolean,
    color: string?,
    range: number?,
    power: number?
): AlarmLightSpec
    local spec: AlarmLightSpec = {
        enabled = enabled,
        color = color,
        range = range,
        power = power,
    }
    table.freeze(spec)
    return spec
end

-- Ambient indicator glow per alarm state (`_air_alarm.dm:526-537`):
-- dark when unpowered/offline, teal normal, yellow warning, red hazard.
local ALARM_LIGHTS: { [AlarmLightFace]: AlarmLightSpec } = {
    off = freeze_light(false, nil, nil, nil),
    normal = freeze_light(true, "#00FFCC", 1.5, 0.26),
    warning = freeze_light(true, "#FFAA00", 1.5, 0.26),
    hazard = freeze_light(true, "#FF0022", 1.5, 0.26),
}
table.freeze(ALARM_LIGHTS)

local PANEL_LIVE: UiLiveFeed = {
    keys = { "parts" },
    linked = { keys = pipe_panel.LINKED_KEYS },
}

type PresetActionSpec = { read key: string, read label: string }

local function freeze_preset_action(key: string, label: string): PresetActionSpec
    local row: PresetActionSpec = { key = key, label = label }
    table.freeze(row)
    return row
end

local PRESET_ACTIONS: { PresetActionSpec } = {
    freeze_preset_action("preset_standard", "lunatic/tfs:ui.air_alarm.preset.standard"),
    freeze_preset_action("preset_cold_room", "lunatic/tfs:ui.air_alarm.preset.cold_room"),
    freeze_preset_action("preset_kitchen", "lunatic/tfs:ui.air_alarm.preset.kitchen"),
    freeze_preset_action("preset_no_checks", "lunatic/tfs:ui.air_alarm.preset.no_checks"),
}
table.freeze(PRESET_ACTIONS)

local ALERT_LABEL_KEYS: { [policy.AlertLevel]: string } = {
    none = "lunatic/tfs:ui.air_alarm.alert.none",
    warning = "lunatic/tfs:ui.air_alarm.alert.warning",
    hazard = "lunatic/tfs:ui.air_alarm.alert.hazard",
}
table.freeze(ALERT_LABEL_KEYS)

local PRESET_LABEL_KEYS: { [policy.TlvPreset]: string } = {
    standard = "lunatic/tfs:ui.air_alarm.preset.standard",
    cold_room = "lunatic/tfs:ui.air_alarm.preset.cold_room",
    kitchen = "lunatic/tfs:ui.air_alarm.preset.kitchen",
    no_checks = "lunatic/tfs:ui.air_alarm.preset.no_checks",
}
table.freeze(PRESET_LABEL_KEYS)

local METRIC_LABEL_KEYS: { [string]: string } = {
    pressure = "lunatic/tfs:ui.air_alarm.metric.pressure",
    temperature = "lunatic/tfs:ui.air_alarm.metric.temperature",
    o2 = "lunatic/tfs:ui.air_alarm.gas.o2",
    n2 = "lunatic/tfs:ui.air_alarm.gas.n2",
    co2 = "lunatic/tfs:ui.air_alarm.gas.co2",
    plasma = "lunatic/tfs:ui.air_alarm.gas.plasma",
    tritium = "lunatic/tfs:ui.air_alarm.gas.tritium",
    hydrogen = "lunatic/tfs:ui.air_alarm.gas.hydrogen",
    n2o = "lunatic/tfs:ui.air_alarm.gas.n2o",
    water = "lunatic/tfs:ui.air_alarm.gas.water",
    ammonia = "lunatic/tfs:ui.air_alarm.gas.ammonia",
    chlorine = "lunatic/tfs:ui.air_alarm.gas.chlorine",
    fluorine = "lunatic/tfs:ui.air_alarm.gas.fluorine",
    hcn = "lunatic/tfs:ui.air_alarm.gas.hcn",
    uf6 = "lunatic/tfs:ui.air_alarm.gas.uf6",
    bromine = "lunatic/tfs:ui.air_alarm.gas.bromine",
    ethanol = "lunatic/tfs:ui.air_alarm.gas.ethanol",
    iodine = "lunatic/tfs:ui.air_alarm.gas.iodine",
    methane = "lunatic/tfs:ui.air_alarm.gas.methane",
    ethane = "lunatic/tfs:ui.air_alarm.gas.ethane",
}
table.freeze(METRIC_LABEL_KEYS)

local BASE_THRESHOLD_KEYS: { string } = {
    "pressure",
    "temperature",
    "o2",
    "co2",
}
table.freeze(BASE_THRESHOLD_KEYS)

-- Loss-safe cache of alarms whose panel has been opened so sweeps skip UI
-- serialization for boxes nobody is viewing (`luau-standards` rule 20).
local panel_opened: { [string]: boolean } = {}

local function keyed_label(key: string, args: { LabelArg }): KeyedUiLabel
    return {
        keyed = {
            reference = { pack = key },
            args = args,
        },
    }
end

local function plain_arg(name: string, value: string): LabelArg
    return { name = name, value = { plain = value } }
end

local function metric_label(key: string): AnyUiLabel
    local label_key = METRIC_LABEL_KEYS[key]
    if label_key ~= nil then
        return ui_label.pack(label_key)
    end
    return { plain = key }
end

local function alert_tone(level: policy.AlertLevel): string
    if level == "hazard" then
        return "off"
    elseif level == "warning" then
        return "idle"
    end
    return "on"
end

local KPA_POLICY: { read policy: "kpa_anchored" } = { policy = "kpa_anchored" }
local DIM_KPA: PressureDimension = { pressure_pa = KPA_POLICY }
local KELVIN_MODE: { read mode: "kelvin" | "celsius" } = { mode = "kelvin" }
local DIM_KELVIN: TemperatureDimension = { temperature_k = KELVIN_MODE }
local CELSIUS_MODE: { read mode: "kelvin" | "celsius" } = { mode = "celsius" }
local DIM_CELSIUS: TemperatureDimension = { temperature_k = CELSIUS_MODE }
local RATIO_INPUT: { read input: "ratio" } = { input = "ratio" }
local DIM_PERCENT_RATIO: PercentRatioDimension = { percent = RATIO_INPUT }
local PREC_FIXED_1: { read fixed: number } = { fixed = 1 }
local PREC_FIXED_2: { read fixed: number } = { fixed = 2 }
local PREC_TRIM_2: { read trim_fixed: number } = { trim_fixed = 2 }
table.freeze(KPA_POLICY)
table.freeze(DIM_KPA)
table.freeze(KELVIN_MODE)
table.freeze(DIM_KELVIN)
table.freeze(CELSIUS_MODE)
table.freeze(DIM_CELSIUS)
table.freeze(RATIO_INPUT)
table.freeze(DIM_PERCENT_RATIO)
table.freeze(PREC_FIXED_1)
table.freeze(PREC_FIXED_2)
table.freeze(PREC_TRIM_2)

local function quantity_arg(
    name: string,
    value: number,
    dimension: WireDimension,
    precision: WirePrecision,
    grouping: "auto" | "never"
): LabelArg
    local quantity: WireQuantitySpec = {
        value = value,
        dimension = dimension,
        precision = precision,
        sign = "ascii",
        grouping = grouping,
    }
    return {
        name = name,
        value = {
            quantity = quantity,
        },
    }
end

local function bound_arg(name: string, value: number): LabelArg
    if value == policy.TLV_VALUE_IGNORE then
        return plain_arg(name, "-")
    end
    return quantity_arg(name, value, "plain_number", PREC_TRIM_2, "never")
end

local function read_status(self: Handle): (StatusRecord, boolean)
    local raw = sim.field.get(self, STATUS_FIELD)
    if type(raw) ~= "table" then
        return {
            mode = "filtering",
            danger = "none",
            preset = "standard",
        }, false
    end
    local mode_val = raw.mode
    local mode: policy.AlarmModeId = if type(mode_val) == "string" and policy.MODE_BY_ID[mode_val] ~= nil
        then mode_val :: policy.AlarmModeId
        else "filtering"
    local danger_val = raw.danger
    local danger: policy.AlertLevel = if danger_val == "warning" or danger_val == "hazard"
        then danger_val :: policy.AlertLevel
        else "none"
    local preset_val = raw.preset
    local preset: policy.TlvPreset = if preset_val == "cold_room"
            or preset_val == "kitchen"
            or preset_val == "no_checks"
        then preset_val :: policy.TlvPreset
        else "standard"
    return {
        mode = mode,
        danger = danger,
        preset = preset,
        manual_alarm = if raw.manual_alarm == true then true else nil,
        emagged = if raw.emagged == true then true else nil,
    }, true
end

local function write_status(self: Handle, status: StatusRecord): ()
    sim.field.set({
        entity = self,
        key = STATUS_FIELD,
        value = {
            mode = status.mode,
            danger = status.danger,
            preset = status.preset,
            manual_alarm = status.manual_alarm,
            emagged = status.emagged,
        },
    })
end

local function read_overrides(self: Handle): policy.TlvOverrides
    local raw = sim.field.get(self, THRESHOLDS_FIELD)
    if type(raw) ~= "table" then
        return {}
    end
    return policy.overrides_from_entries(raw :: { policy.TlvOverrideEntry })
end

local function write_overrides(self: Handle, overrides: policy.TlvOverrides): ()
    local entries = policy.overrides_to_entries(overrides)
    if #entries == 0 then
        sim.field.clear({ entity = self, key = THRESHOLDS_FIELD })
    else
        sim.field.set({ entity = self, key = THRESHOLDS_FIELD, value = entries })
    end
end

local function sync_light(self: Handle, face: AlarmLightFace): ()
    local spec = ALARM_LIGHTS[face]
    local cur = sim.light.read(self)
    if not spec.enabled then
        if cur ~= nil and cur.enabled then
            sim.light.set({ entity = self, enabled = false })
        end
        return
    end
    local want_range = spec.range or 1.5
    local want_power = spec.power or 0.26
    if
        cur == nil
        or not cur.enabled
        or cur.color ~= spec.color
        or math.abs(cur.range - want_range) > 1e-4
        or math.abs(cur.power - want_power) > 1e-4
    then
        sim.light.set({
            entity = self,
            enabled = true,
            color = spec.color,
            range = want_range,
            power = want_power,
        })
    end
end

local function sync_appearance(self: Handle, online: boolean, danger: policy.AlertLevel): ()
    local face: AlarmLightFace = if not online
        then "off"
        elseif danger == "hazard" then "hazard"
        elseif danger == "warning" then "warning"
        else "normal"
    if self.state ~= face then
        sim.appearance.set_state({ entity = self, state = face })
    end
    sync_light(self, face)
end

-- Drive every online joined vent and gas scrubber through the reach proxy
-- (`air_alarm_modes.dm:39-226` over `sim.query.link_members`).
local function apply_mode_to_members(self: Handle, mode: policy.AlarmModeId): number
    local driven = 0
    for _, member in sim.query.link_members(self) do
        if not member.alive then
            continue
        end
        local ms = sim.link_state(member)
        if ms == nil or ms.suspended then
            continue
        end
        local now = sim.property.read(member)
        if now == nil then
            continue
        end
        local values = policy.vent_values_for_mode(mode, now)
            or policy.scrubber_values_for_mode(mode, now)
        if values ~= nil then
            local refused = sim.property.set({
                subject = member,
                values = values,
                remote = true,
            })
            if refused == nil then
                driven += 1
            end
        end
    end
    return driven
end

local function build_panel(
    status: StatusRecord,
    overrides: policy.TlvOverrides,
    eval: policy.AtmosEvaluation?
): ({ [string]: any }, { [string]: number })
    local atmos_section = ui_label.pack("lunatic/tfs:ui.air_alarm.section.atmosphere")
    local threshold_section = ui_label.pack("lunatic/tfs:ui.air_alarm.section.thresholds")
    local readouts: { { [string]: any } } = {}
    local mode_spec = policy.MODE_BY_ID[status.mode]

    readouts[#readouts + 1] = {
        section = atmos_section,
        label = ui_label.pack("lunatic/tfs:ui.air_alarm.label.alert"),
        value = ui_label.pack(ALERT_LABEL_KEYS[status.danger]),
        tone = alert_tone(status.danger),
    }
    readouts[#readouts + 1] = {
        section = atmos_section,
        label = ui_label.pack("lunatic/tfs:ui.air_alarm.label.mode"),
        value = ui_label.pack(mode_spec.label_key),
        tone = if mode_spec.danger then "off" else "on",
    }
    if eval ~= nil then
        readouts[#readouts + 1] = {
            section = atmos_section,
            label = ui_label.pack("lunatic/tfs:ui.air_alarm.metric.pressure"),
            value = keyed_label("lunatic/tfs:ui.air_alarm.value.kpa", {
                quantity_arg("value", eval.pressure_kpa * 1000, DIM_KPA, PREC_FIXED_1, "never"),
            }),
            tone = alert_tone(eval.pressure_alert),
        }
        readouts[#readouts + 1] = {
            section = atmos_section,
            label = ui_label.pack("lunatic/tfs:ui.air_alarm.metric.temperature"),
            value = keyed_label("lunatic/tfs:ui.air_alarm.value.temp", {
                quantity_arg("kelvin", eval.temp_k, DIM_KELVIN, PREC_FIXED_1, "never"),
                quantity_arg("celsius", eval.temp_k, DIM_CELSIUS, PREC_FIXED_1, "never"),
            }),
            tone = alert_tone(eval.temp_alert),
        }
        for _, gas in eval.gases do
            readouts[#readouts + 1] = {
                section = atmos_section,
                label = metric_label(gas.key),
                value = keyed_label("lunatic/tfs:ui.air_alarm.value.gas", {
                    quantity_arg("kpa", gas.partial_kpa * 1000, DIM_KPA, PREC_FIXED_2, "never"),
                    quantity_arg("pct", gas.share, DIM_PERCENT_RATIO, PREC_FIXED_1, "never"),
                }),
                tone = alert_tone(gas.alert),
            }
        end
    else
        readouts[#readouts + 1] = {
            section = atmos_section,
            label = ui_label.pack("lunatic/tfs:ui.air_alarm.metric.pressure"),
            value = ui_label.pack("lunatic/tfs:ui.air_alarm.value.offline"),
            tone = "off",
        }
        readouts[#readouts + 1] = {
            section = atmos_section,
            label = ui_label.pack("lunatic/tfs:ui.air_alarm.metric.temperature"),
            value = ui_label.pack("lunatic/tfs:ui.air_alarm.value.offline"),
            tone = "off",
        }
    end

    readouts[#readouts + 1] = {
        section = threshold_section,
        label = ui_label.pack("lunatic/tfs:ui.air_alarm.label.preset"),
        value = ui_label.pack(PRESET_LABEL_KEYS[status.preset]),
        tone = "idle",
    }
    local shown_keys: { string } = {}
    local seen_keys: { [string]: boolean } = {}
    for _, key in BASE_THRESHOLD_KEYS do
        shown_keys[#shown_keys + 1] = key
        seen_keys[key] = true
    end
    local extra_overrides: { string } = {}
    for key in overrides do
        if not seen_keys[key] then
            extra_overrides[#extra_overrides + 1] = key
        end
    end
    table.sort(extra_overrides)
    for _, key in extra_overrides do
        shown_keys[#shown_keys + 1] = key
    end
    for _, key in shown_keys do
        local tlv = policy.effective_tlv(key, overrides, status.preset)
        readouts[#readouts + 1] = {
            section = threshold_section,
            label = metric_label(key),
            value = keyed_label("lunatic/tfs:ui.air_alarm.value.tlv", {
                bound_arg("hmin", tlv.hazard_min),
                bound_arg("wmin", tlv.warning_min),
                bound_arg("wmax", tlv.warning_max),
                bound_arg("hmax", tlv.hazard_max),
            }),
        }
    end

    local actions_view: { { [string]: any } } = {}
    local actions_map: { [string]: number } = {}
    for key, max_len in pipe_panel.REMOTE_ACTIONS do
        actions_map[key] = max_len
    end
    for _, spec in policy.MODES do
        if not spec.emag or status.emagged == true then
            actions_map[spec.action_key] = 0
            actions_view[#actions_view + 1] = {
                key = spec.action_key,
                label = ui_label.pack(spec.label_key),
            }
        end
    end
    actions_map.alarm_trigger = 0
    actions_view[#actions_view + 1] = {
        key = "alarm_trigger",
        label = ui_label.pack("lunatic/tfs:ui.air_alarm.action.trigger_alarm"),
    }
    actions_map.alarm_reset = 0
    actions_view[#actions_view + 1] = {
        key = "alarm_reset",
        label = ui_label.pack("lunatic/tfs:ui.air_alarm.action.reset_alarm"),
    }
    for _, row in PRESET_ACTIONS do
        actions_map[row.key] = 0
        actions_view[#actions_view + 1] = {
            key = row.key,
            label = ui_label.pack(row.label),
        }
    end
    actions_map.set_threshold = 48
    actions_view[#actions_view + 1] = {
        key = "set_threshold",
        label = ui_label.pack("lunatic/tfs:ui.air_alarm.action.set_threshold"),
        input_label = ui_label.pack("lunatic/tfs:ui.air_alarm.input.set_threshold"),
        max_length = 48,
    }
    actions_map.reset_threshold = 48
    actions_view[#actions_view + 1] = {
        key = "reset_threshold",
        label = ui_label.pack("lunatic/tfs:ui.air_alarm.action.reset_threshold"),
        input_label = ui_label.pack("lunatic/tfs:ui.air_alarm.input.reset_threshold"),
        max_length = 48,
    }

    local view: { [string]: any } = {
        mode = status.mode,
        danger = status.danger,
        preset = status.preset,
        manual_alarm = status.manual_alarm == true,
        readouts = readouts,
        actions = actions_view,
    }
    return view, actions_map
end

local function refresh_panel_with(
    self: Handle,
    status: StatusRecord,
    overrides: policy.TlvOverrides,
    eval: policy.AtmosEvaluation?
): ()
    local view, actions_map = build_panel(status, overrides, eval)
    ui.update_all({
        owner = self,
        view = view,
        actions = actions_map,
        include_native = true,
    })
end

-- Evaluate `self`'s tile against `status`/`overrides` without reading back any
-- queued field writes from the current handler transaction.
local function evaluate_and_sync(
    self: Handle,
    status: StatusRecord,
    overrides: policy.TlvOverrides,
    force_write: boolean,
    allow_warn: boolean
): (StatusRecord, policy.AtmosEvaluation?)
    local ls = sim.link_state(self)
    local online = sim.is_powered(self) and ls ~= nil and not ls.suspended
    if not online then
        if force_write then
            write_status(self, status)
        end
        sync_appearance(self, false, status.danger)
        return status, nil
    end

    local tile = self.tile
    local read = if tile ~= nil then sim.matter_read(tile.matter) else nil
    local eval = if read ~= nil
        then policy.evaluate_matter(read, overrides, status.preset)
        else nil

    local next_mode = status.mode
    if eval ~= nil and policy.should_cycle_replace(next_mode, eval.pressure_kpa) then
        next_mode = "filtering"
        apply_mode_to_members(self, "filtering")
    end

    local next_danger: policy.AlertLevel = if status.manual_alarm == true
        then "hazard"
        elseif eval ~= nil then eval.danger
        else "none"

    local changed = force_write or next_mode ~= status.mode or next_danger ~= status.danger
    local final_status: StatusRecord = {
        mode = next_mode,
        danger = next_danger,
        preset = status.preset,
        manual_alarm = status.manual_alarm,
        emagged = status.emagged,
    }
    if changed then
        write_status(self, final_status)
    end
    sync_appearance(self, true, next_danger)

    if allow_warn and tile ~= nil and eval ~= nil and eval.warning_key ~= nil then
        local flags: AlarmFlagsRecord = sim.field.get(self, ALARM_FLAGS_FIELD) or {}
        local now_tick = sim.tick()
        local cooldown = sim.ticks(policy.WARNING_COOLDOWN_S)
        local last_warn = flags.warn_tick
        if last_warn == nil or now_tick - last_warn >= cooldown then
            local refused = sim.timer.schedule({
                id = WARN_TIMER,
                scope = self,
                delay_seconds = sim.seconds(1),
                payload = eval.warning_key,
            })
            if refused == nil then
                sim.field.set({
                    entity = self,
                    key = ALARM_FLAGS_FIELD,
                    value = {
                        deadly = flags.deadly,
                        unbreathable = flags.unbreathable,
                        dirty = flags.dirty,
                        warn_tick = now_tick,
                    },
                })
            end
        end
    end

    return final_status, eval
end

-- Evaluate the alarm's tile against its TLV table, advance Cycle mode when
-- depressurized, update appearance/light, and broadcast spoken hazard warnings
-- on tg's 10 s cooldown (`_air_alarm.dm:1,134-139,573-637`).
function air_alarm_control.sync_alarm(
    self: Handle,
    allow_warn: boolean
): (StatusRecord, policy.TlvOverrides, policy.AtmosEvaluation?)
    local status, existed = read_status(self)
    local overrides = read_overrides(self)
    local latest, eval = evaluate_and_sync(self, status, overrides, not existed, allow_warn)
    return latest, overrides, eval
end

function air_alarm_control.open_panel(ev: InteractionUsePayload): boolean
    if ev.gesture ~= "primary" then
        return false
    end
    local held = ev.implement
    if held ~= nil and held.prototype ~= nil and DECLINED_PROTOS[held.prototype] then
        return false
    end
    local self = ev.subject
    local status, overrides, eval = air_alarm_control.sync_alarm(self, false)
    local view, actions_map = build_panel(status, overrides, eval)
    panel_opened[tostring(self)] = true
    ui.open({
        viewer = ev.actor,
        owner = self,
        view = view,
        actions = actions_map,
        live = PANEL_LIVE,
        include_native = true,
    })
    if held == nil then
        local said = device_link.line(self, NOUN, MEMBER)
            or sim.msg("lunatic/tfs:lib.device_link.no_card", {})
        sim.message.send({ recipient = ev.actor, message = said })
    end
    return true
end

local function refuse_act(actor: Handle, key: string): boolean
    local mind = actor.mind
    if mind ~= nil then
        sim.message.notify({ audience = mind, message = sim.msg(key, {}) })
    end
    return true
end

function air_alarm_control.handle_act(ev: InteractionActPayload): any
    local action = ev.action
    if pipe_panel.REMOTE_ACTIONS[action] ~= nil then
        return pipe_panel.remote_act(ev)
    end

    local mode_spec = policy.MODE_BY_ACTION[action]
    local preset = policy.PRESET_BY_ACTION[action]
    local is_alarm_action = mode_spec ~= nil
        or preset ~= nil
        or action == "alarm_trigger"
        or action == "alarm_reset"
        or action == "set_threshold"
        or action == "reset_threshold"
    if not is_alarm_action then
        return { replaced = false }
    end

    local self = ev.subject
    local ls = sim.link_state(self)
    if not sim.is_powered(self) or ls == nil or ls.suspended then
        return refuse_act(ev.actor, "lunatic/tfs:ui.air_alarm.offline")
    end
    if ls.locked == true then
        return refuse_act(ev.actor, "lunatic/tfs:ui.air_alarm.locked")
    end

    local status, existed = read_status(self)
    local overrides = read_overrides(self)
    local status_dirty = not existed

    if mode_spec ~= nil then
        if mode_spec.emag and status.emagged ~= true then
            return refuse_act(ev.actor, "lunatic/tfs:ui.air_alarm.emag_required")
        end
        status.mode = mode_spec.id
        status_dirty = true
        local driven = apply_mode_to_members(self, mode_spec.id)
        sim.ledger.record({
            kind = "lunatic/tfs:air_alarm_mode",
            fields = { alarm = self, mode = mode_spec.id, members = driven },
        })
    elseif action == "alarm_trigger" then
        status.manual_alarm = true
        status.danger = "hazard"
        status_dirty = true
    elseif action == "alarm_reset" then
        status.manual_alarm = nil
        status_dirty = true
    elseif preset ~= nil then
        status.preset = preset
        status_dirty = true
        overrides = {}
        sim.field.clear({ entity = self, key = THRESHOLDS_FIELD })
        sim.ledger.record({
            kind = "lunatic/tfs:air_alarm_threshold",
            fields = { alarm = self, preset = preset },
        })
    elseif action == "set_threshold" then
        local raw = if type(ev.value) == "string" then ev.value else ""
        local edit = policy.parse_threshold_set(raw)
        if edit == nil then
            return refuse_act(ev.actor, "lunatic/tfs:ui.air_alarm.invalid_threshold")
        end
        overrides = policy.apply_threshold_edit(overrides, edit, status.preset)
        write_overrides(self, overrides)
        sim.ledger.record({
            kind = "lunatic/tfs:air_alarm_threshold",
            fields = { alarm = self, metric = edit.metric, bound = edit.bound, value = edit.value },
        })
    elseif action == "reset_threshold" then
        local raw = if type(ev.value) == "string" then ev.value else ""
        local edit = policy.parse_threshold_reset(raw)
        if edit == nil then
            return refuse_act(ev.actor, "lunatic/tfs:ui.air_alarm.invalid_threshold")
        end
        overrides = policy.apply_threshold_edit(overrides, edit, status.preset)
        write_overrides(self, overrides)
        sim.ledger.record({
            kind = "lunatic/tfs:air_alarm_threshold",
            fields = { alarm = self, metric = edit.metric, bound = edit.bound, reset = true },
        })
    end

    sim.sound.play({ sound = CLICK, at = ev.at })
    local latest, eval = evaluate_and_sync(self, status, overrides, status_dirty, false)
    refresh_panel_with(self, latest, overrides, eval)
    return true
end

function air_alarm_control.on_initialize(ev: EntityInitializeDonePayload): ()
    local entity = ev.entity
    sim.tag.add({ entity = entity, tag = WATCH_TAG })
    air_alarm_control.sync_alarm(entity, false)
    sim.timer.schedule({
        id = BOOT_TIMER,
        scope = entity,
        delay_seconds = BOOT_DELAY_SECONDS,
        payload = nil,
    })
end

function air_alarm_control.on_boot_timer(ev: TimerFirePayload): ()
    local entity = ev.scope_entity
    if entity == nil or not entity.alive then
        return
    end
    local status, overrides, eval = air_alarm_control.sync_alarm(entity, false)
    if panel_opened[tostring(entity)] then
        refresh_panel_with(entity, status, overrides, eval)
    end
end

function air_alarm_control.on_warn_timer(ev: TimerFirePayload): ()
    local entity = ev.scope_entity
    local key = ev.payload
    if entity == nil or not entity.alive or type(key) ~= "string" then
        return
    end
    if not sim.is_powered(entity) then
        return
    end
    local tile = entity.tile
    if tile == nil then
        return
    end
    sim.message.broadcast({
        at = tile,
        radius = WARNING_BROADCAST_RADIUS,
        message = sim.msg(key, {}),
    })
end

function air_alarm_control.on_sweep_page(ev: SweepPagePayload): ()
    for _, entity in ev.entities do
        if not entity.alive then
            panel_opened[tostring(entity)] = nil
            continue
        end
        local status, overrides, eval = air_alarm_control.sync_alarm(entity, true)
        if panel_opened[tostring(entity)] then
            refresh_panel_with(entity, status, overrides, eval)
        end
    end
end

function air_alarm_control.on_round_end(): ()
    table.clear(panel_opened)
end

function air_alarm_control.on_lock_done(ev: LinkLockDonePayload): ()
    if ev.result ~= "done" or not ev.self.alive then
        return
    end
    local status, overrides, eval = air_alarm_control.sync_alarm(ev.self, false)
    if panel_opened[tostring(ev.self)] then
        refresh_panel_with(ev.self, status, overrides, eval)
    end
end

-- Read fresh room hazard bands off everything within one hop (`link_reach`)
-- for the ceiling-light relay (`tests/power/hazard_lighting_test.luau`).
local function derive_room_hazards(self: Handle): (boolean, boolean)
    local deadly = false
    local unbreathable = false
    for _, node in sim.query.link_reach(self) do
        local level = sim.hazard_level(node)
        if level == "deadly" then
            deadly = true
        elseif level == "unbreathable" then
            unbreathable = true
        end
    end
    return deadly, unbreathable
end

function air_alarm_control.on_hazard_message(ev: LinkMessageDonePayload): ()
    if ev.relation ~= "child" and ev.relation ~= "sibling" then
        return
    end
    local payload = ev.payload
    if type(payload) ~= "table" or payload.kind ~= netmsg.ATMOS_HAZARD then
        return
    end
    local self = ev.self
    local last: AlarmFlagsRecord = sim.field.get(self, ALARM_FLAGS_FIELD) or {}
    local now_deadly, now_unbreathable = derive_room_hazards(self)
    local again = last.dirty == true
    local unsent = false
    for _, band in BANDS do
        local active = if band == "deadly" then now_deadly else now_unbreathable
        local prev = if band == "deadly" then last.deadly == true else last.unbreathable == true
        if again or prev ~= active then
            local refused = sim.link.emit({
                subject = self,
                payload = netmsg.light_flag(if active then "set" else "clear", band),
            })
            unsent = unsent or refused ~= nil
        end
    end
    sim.field.set({
        entity = self,
        key = ALARM_FLAGS_FIELD,
        value = {
            deadly = now_deadly,
            unbreathable = now_unbreathable,
            dirty = if unsent then true else nil,
            warn_tick = last.warn_tick,
        },
    })
    local status, overrides, eval = air_alarm_control.sync_alarm(self, false)
    if panel_opened[tostring(self)] then
        refresh_panel_with(self, status, overrides, eval)
    end
end

function air_alarm_control.on_emit_done(ev: LinkEmitDonePayload): ()
    if ev.result == "done" then
        return
    end
    local self = ev.self
    local last: AlarmFlagsRecord = sim.field.get(self, ALARM_FLAGS_FIELD) or {}
    sim.field.set({
        entity = self,
        key = ALARM_FLAGS_FIELD,
        value = {
            deadly = last.deadly,
            unbreathable = last.unbreathable,
            dirty = true,
            warn_tick = last.warn_tick,
        },
    })
end

return air_alarm_control
