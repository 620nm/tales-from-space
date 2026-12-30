-- Wearable shift dosimeter badge: clips onto the ID slot, integrates
-- cumulative equivalent and absorbed shift dose (`tracks_total = true`), and
-- darkens from clear (`idle`) to amber (`warn`, 5 mSv) to red (`exposed`, 50 mSv).
local action_rules = require("@lib/action_rules")
local instruments = require("@lib/radiation/instruments")
local physical_profiles = require("@lib/physical_profiles")

local READ_LABEL = "lunatic/tfs:ui.affordance.read_dose_badge"
local RESET_LABEL = "lunatic/tfs:ui.affordance.reset_dose_badge"

local content = {
    id = "dose_badge",
    category = "wearables",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.dose_badge.name",
    name = "dose badge",
    sprite = "dose_badge",
    slot = "id",
    pickup_sound = "id_card_pickup",
    drop_sound = "id_card_drop",
    gestures = { "alt_primary" },
    states = { "idle", "warn", "exposed" },
    state = "idle",
    state_sprites = {
        idle = "dose_badge",
        warn = "dose_badge_warn",
        exposed = "dose_badge_exposed",
    },
    interaction_labels = {
        self = { label = READ_LABEL },
        alt_primary = { label = RESET_LABEL },
    },
    receives_radiation = {
        area_m2 = 0.002,
        tracks_total = true,
        thresholds = {
            { id = "warn", metric = "total_sv", above = instruments.BADGE_WARN_SV },
            { id = "exposed", metric = "total_sv", above = instruments.BADGE_EXPOSED_SV },
        },
    },
    examine = {
        flavor = "A clip-on personal dosimeter badge that tracks cumulative "
            .. "shift exposure and shifts from clear to amber (5 mSv) to red (50 mSv).",
    },
    actions = {
        action_rules.self_use("read_dose_badge"),
        action_rules.gesture_use("reset_dose_badge", "alt_primary", RESET_LABEL),
    },
}

if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    instruments.attach_dose_badge(behavior)
end

return content
