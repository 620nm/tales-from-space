local physical_profiles = require("@lib/physical_profiles")
-- Cybernetic brain housed inside android shells
-- (tgstation/code/modules/mob/living/carbon/human/species_types/android.dm:30,
-- code/modules/mob/living/brain/brain_cybernetic.dm:1-7).
--
-- Inherits BRAIN_DAMAGE_DEATH 200, low_threshold 45, high_threshold 120,
-- and heal_per_s 0 from brain_item.dm:18-20. Robotic organs do not decay.
return {
    id = "organ_cybernetic_brain",
    category = "anatomy/organs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.organ_cybernetic_brain.name",
    name = "cybernetic brain",
    sprite = "organ_cybernetic_brain",
    organ = {
        slot = "brain",
        max_health = 200,
        low = 45,
        high = 120,
        heal_per_s = 0,
        decay_per_s = 0,
        robotic = true,
        tags = { "brain", "robotic" },
        curve = { { 0, 1 }, { 0.6, 1 }, { 1, 0 } },
        vital = true,
        mind_seat = true,
    },
}
