local physical_profiles = require("@lib/physical_profiles")
-- Robotic pelvis part for the android body plan.
-- tg folds the groin zone into the chest (`robot_bodyparts.dm:211-250`,
-- `android_parts.dm:10-11`); here it uses the core torso max and coeff with
-- robotic modifiers and leak_scale 0 (TRAIT_NOBLOOD).
return {
    id = "android_pelvis",
    category = "anatomy/limbs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.android_pelvis.name",
    name = "android pelvis",
    sprite = "android_part_pelvis",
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
