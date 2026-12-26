local physical_profiles = require("@lib/physical_profiles")
-- Robotic right arm part for the android body plan
-- (tgstation/code/modules/surgery/bodyparts/robot_bodyparts.dm:55-90,
-- species_parts/android_parts.dm:16-17).
--
-- Same numbers as `android_l_arm`.
return {
    id = "android_r_arm",
    category = "anatomy/limbs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.android_r_arm.name",
    name = "android right arm",
    sprite = "android_part_r_arm",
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
