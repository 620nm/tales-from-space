local physical_profiles = require("@lib/physical_profiles")
-- Robotic head part for the android body plan
-- (tgstation/code/modules/surgery/bodyparts/robot_bodyparts.dm:384-421,
-- species_parts/android_parts.dm:7-8).
--
-- max_damage inherits LIMB_MAX_HP_CORE 200 and body_damage_coeff 1;
-- brute_modifier and burn_modifier are 0.8. TRAIT_NOBLOOD sets leak_scale 0.
return {
    id = "android_head",
    category = "anatomy/limbs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.android_head.name",
    name = "android head",
    sprite = "android_part_head",
    part = {
        max = 200,
        coeff = 1,
        leak_scale = 0,
        robotic = true,
        tags = { "head", "robotic" },
        efficiency = { { 0, 1 }, { 1, 1 } },
        pool_mod = { brute = 0.8, burn = 0.8 },
    },
}
