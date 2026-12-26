local physical_profiles = require("@lib/physical_profiles")
-- Robotic chest part for the android body plan
-- (tgstation/code/modules/surgery/bodyparts/robot_bodyparts.dm:211-250,
-- species_parts/android_parts.dm:10-11).
--
-- max_damage inherits LIMB_MAX_HP_CORE 200 and body_damage_coeff 1;
-- brute_modifier and burn_modifier are 0.8. TRAIT_NOBLOOD omits fluid and
-- circulation and sets leak_scale 0.
return {
    id = "android_chest",
    category = "anatomy/limbs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.android_chest.name",
    name = "android chest",
    sprite = "android_part_chest",
    part = {
        max = 200,
        coeff = 1,
        leak_scale = 0,
        robotic = true,
        tags = { "torso", "robotic" },
        efficiency = { { 0, 1 }, { 1, 1 } },
        pool_mod = { brute = 0.8, burn = 0.8 },
    },
}
