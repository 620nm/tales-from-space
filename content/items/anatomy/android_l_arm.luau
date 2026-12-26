local physical_profiles = require("@lib/physical_profiles")
-- Robotic left arm part for the android body plan
-- (tgstation/code/modules/surgery/bodyparts/robot_bodyparts.dm:14-48,
-- species_parts/android_parts.dm:13-14).
--
-- max_damage inherits LIMB_MAX_HP_DEFAULT 50 and body_damage_coeff 0.75;
-- brute_modifier and burn_modifier are 0.8, disabling_threshold_percentage 1.
-- TRAIT_NOBLOOD sets leak_scale 0.
return {
    id = "android_l_arm",
    category = "anatomy/limbs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.android_l_arm.name",
    name = "android left arm",
    sprite = "android_part_l_arm",
    part = {
        max = 50,
        coeff = 0.75,
        leak_scale = 0,
        robotic = true,
        tags = { "arm", "robotic" },
        efficiency = { { 0, 1 }, { 1, 1 } },
        pool_mod = { brute = 0.8, burn = 0.8 },
    },
}
