local physical_profiles = require("@lib/physical_profiles")

-- Matching lead-impregnated protective hood covering the head and neck
-- (`headwear` slot, body_share 0.20 in content/part_tree.luau). Pair it with
-- `rad_suit` (`suit`, 0.70) to shield 90% of external body share.
--
-- tg: /obj/item/clothing/head/utility/radiation
-- (code/modules/clothing/suits/utility.dm:191-213).
--
-- Uses the same physical shielding (~1.0 mm Pb-equivalent rubberized cloth)
-- and tuned gamma/neutron resistance as `rad_suit` (docs/RADIATION.md,
-- radiation suit and hood resistance).
return {
    id = "rad_hood",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.rad_hood.name",
    name = "radiation hood",
    sprite = "rad_hood",
    worn_sprite = "worn_rad_hood",
    inhand_sprite = { "held_rad_hood_l", "held_rad_hood_r" },
    pickup_sound = "cloth_pickup",
    drop_sound = "cloth_drop",
    slot = "headwear",
    covers_slots = { "headwear" },
    shielding = {
        { material = "lead", kg_per_m2 = 11.3 },
        { material = "cloth", kg_per_m2 = 2.5 },
        { material = "plastic", kg_per_m2 = 2.0 },
    },
    resistance = {
        kinds = {
            gamma = { factor = 0.12 },
            neutron = { factor = 0.50 },
        },
    },
    examine = {
        flavor = "A heavy lead-impregnated hood with a tinted visor for radiological work. "
            .. "The label reads: 'Made with lead. Please do not consume insulation.'",
    },
}
