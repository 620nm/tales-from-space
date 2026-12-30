-- Handheld Geiger counter: toggles ON/OFF to run a Poisson click/buzz audio
-- ticker whose rate scales linearly with true ambient dose rate, and scans
-- people, items, and tiles for dose rate and surface-film contamination.
--
-- tg: /obj/item/geiger_counter (code/game/objects/items/devices/geiger_counter.dm:1).
local action_rules = require("@lib/action_rules")
local instruments = require("@lib/radiation/instruments")
local physical_profiles = require("@lib/physical_profiles")
local ui_label = require("@lib/ui_label")

local TURN_ON = "lunatic/tfs:ui.affordance.turn_on"
local TURN_OFF = "lunatic/tfs:ui.affordance.turn_off"
local OFF_REFUSE = ui_label.pack("lunatic/tfs:lib.radiation.instruments.geiger_off_refuse")
local IS_OFF: action_rules.Selector = action_rules.fact("target.state", "off")
local IS_ON: action_rules.Selector = { ["not"] = IS_OFF }
local HELD_OFF: action_rules.Selector = action_rules.fact("held.state", "off")

local scan_body = action_rules.attack("scan_radiation")
scan_body.id = "scan_radiation_body"
scan_body.refuse = { { when = HELD_OFF, label = OFF_REFUSE } }

local scan_target = action_rules.primary("scan_radiation", {
    any = {
        action_rules.kind("item"),
        action_rules.kind("machine"),
        action_rules.kind("door"),
        action_rules.kind("component"),
        action_rules.kind("turf"),
    },
})
scan_target.id = "scan_radiation_target"
scan_target.refuse = { { when = HELD_OFF, label = OFF_REFUSE } }

local content = {
    id = "geiger_counter",
    category = "tools",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.geiger_counter.name",
    name = "Geiger counter",
    sprite = "geiger_off",
    inhand_sprite = { "held_geiger_l", "held_geiger_r" },
    pickup_sound = "analyzer_pickup",
    drop_sound = "analyzer_drop",
    acts_on_items = true,
    gestures = { "secondary" },
    states = { "off", "idle", "low", "med", "high", "extreme" },
    state = "off",
    state_sprites = {
        off = "geiger_off",
        idle = "geiger_idle",
        low = "geiger_low",
        med = "geiger_med",
        high = "geiger_high",
        extreme = "geiger_extreme",
    },
    interaction_labels = {
        self = {
            label = TURN_OFF,
            states = { off = TURN_ON },
        },
        secondary = {
            label = TURN_OFF,
            states = { off = TURN_ON },
        },
    },
    receives_radiation = {
        area_m2 = 0.002,
        tracks_total = false,
        thresholds = {
            { id = "low", metric = "rate_sv_s", above = instruments.GEIGER_LOW_SV_S },
            { id = "med", metric = "rate_sv_s", above = instruments.GEIGER_MED_SV_S },
            { id = "high", metric = "rate_sv_s", above = instruments.GEIGER_HIGH_SV_S },
            { id = "extreme", metric = "rate_sv_s", above = instruments.GEIGER_EXTREME_SV_S },
        },
    },
    examine = {
        flavor = "A handheld Geiger-Muller counter. Clicks at a rate proportional "
            .. "to ambient ionizing radiation while switched on, saturating into "
            .. "a continuous buzz in severe fields.",
    },
    actions = {
        scan_body,
        scan_target,
        action_rules.gesture_use("self_turn_on", "self", TURN_ON, IS_OFF),
        action_rules.gesture_use("self_turn_off", "self", TURN_OFF, IS_ON),
        action_rules.gesture_use("secondary_turn_on", "secondary", TURN_ON, IS_OFF),
        action_rules.gesture_use("secondary_turn_off", "secondary", TURN_OFF, IS_ON),
    },
}

if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    instruments.attach_geiger(behavior)
end

return content
