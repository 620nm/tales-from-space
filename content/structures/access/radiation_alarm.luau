-- Wall-mounted radiation alarm: monitors ambient dose rate on its tile,
-- signals warning/hazard indicator states on edge-latched threshold crossings,
-- sounds `radiation_alarm` once per hazard crossing, emits a device-network
-- alert, and commands linked radiation shutters to close.
local instruments = require("@lib/radiation/instruments")
local ui_label = require("@lib/ui_label")

local HAND_FULL = ui_label.pack("lunatic/tfs:entity.radiation_alarm.hand_full")
local EMPTY_HAND = { fact = "held.present", value = "false" }

local function faces(stem: string): { north: string, south: string, east: string, west: string }
    return {
        north = stem .. "_n",
        south = stem .. "_s",
        east = stem .. "_e",
        west = stem .. "_w",
    }
end

return {
    id = "radiation_alarm",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.radiation_alarm.name",
    name = "radiation alarm",
    sprite = "radiation_alarm_normal",
    mount = true,
    script = "radiation_alarm",
    states = { "normal", "warning", "hazard", "off" },
    scripted_states = { "normal", "warning", "hazard", "off" },
    state_sprites = {
        normal = "radiation_alarm_normal",
        warning = "radiation_alarm_warning",
        hazard = "radiation_alarm_hazard",
        off = "radiation_alarm_off",
    },
    facing_sprites = {
        normal = faces("radiation_alarm_normal"),
        warning = faces("radiation_alarm_warning"),
        hazard = faces("radiation_alarm_hazard"),
        off = faces("radiation_alarm_off"),
    },
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "nearest",
        reads_siblings = true,
        class = "radiation_alarm",
    },
    receives_radiation = {
        area_m2 = 0.01,
        tracks_total = false,
        thresholds = {
            { id = "warning", metric = "rate_sv_s", above = instruments.ALARM_WARNING_SV_S },
            { id = "hazard", metric = "rate_sv_s", above = instruments.ALARM_HAZARD_SV_S },
        },
    },
    actions = {
        {
            id = "toggle_alarm",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.silence_alarm",
            visible = { ["not"] = { fact = "target.state", value = "off" } },
            held = EMPTY_HAND,
            needs = HAND_FULL,
        },
        {
            id = "toggle_alarm",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.arm_alarm",
            visible = { fact = "target.state", value = "off" },
            held = EMPTY_HAND,
            needs = HAND_FULL,
        },
    },
    examine = {
        flavor = "A wall-mounted radiological monitor linked into the compartment "
            .. "device network. Sounds an alarm and seals linked shutters when "
            .. "ambient dose rates cross the hazard threshold.",
    },
    build = {
        sound = "smash",
        on = { "component:wall", "component:reinforced_wall", "component:lead_wall" },
        with = { metal = 1 },
        secs = 2.0,
        start = "lunatic/tfs:entity.radiation_alarm.build.start",
        done = "lunatic/tfs:entity.radiation_alarm.build.done",
    },
    transitions = {
        {
            sound = "smash",
            tool = "screwdriver",
            secs = 2.0,
            gone = true,
            yields = { metal = 1 },
            start = "lunatic/tfs:entity.radiation_alarm.remove.start",
            done = "lunatic/tfs:entity.radiation_alarm.remove.done",
        },
    },
}
