local physical_profiles = require("@lib/physical_profiles")
-- Robotic right leg part for the android body plan
-- (tgstation/code/modules/surgery/bodyparts/robot_bodyparts.dm:154-190,
-- species_parts/android_parts.dm:22-23).
--
-- Same numbers as `android_l_leg`.
return {
    id = "android_r_leg",
    category = "anatomy/limbs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.android_r_leg.name",
    name = "android right leg",
    sprite = "android_part_r_leg",
    part = {
        max = 50,
        coeff = 0.75,
        leak_scale = 0,
        robotic = true,
        tags = { "leg", "robotic" },
        efficiency = { { 0, 1 }, { 1, 1 } },
        pool_mod = { brute = 0.8, burn = 0.8 },
    },
}
