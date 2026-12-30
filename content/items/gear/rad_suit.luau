local physical_profiles = require("@lib/physical_profiles")

-- Lead-impregnated rubberized protective suit worn over the jumpsuit to cut
-- ionizing radiation across the torso, arms, and legs (`suit` slot, body_share
-- 0.70 in content/part_tree.luau).
--
-- tg: /obj/item/clothing/suit/utility/radiation
-- (code/modules/clothing/suits/utility.dm:215-239), which uses HIDEJUMPSUIT
-- (`conceals = { "uniform" }`).
--
-- Physical shielding: ~1.0 mm lead-rubber equivalent (11.3 kg/m2 lead) plus
-- heavy protective textile (2.5 kg/m2 cloth) and elastomer liner (2.0 kg/m2
-- plastic). Real mass stops alpha and beta completely over the covered slot,
-- but 1.0 mm Pb only trims 1 MeV gamma by ~10.6%.
--
-- Tuned resistance (docs/RADIATION.md, radiation suit and hood resistance):
-- `gamma` factor 0.12 and `neutron` factor 0.50 make the suit genuinely worth
-- wearing in hot rooms (~89% local gamma attenuation, ~62.5% whole-body cut
-- alone, ~80.3% paired with `rad_hood`) without turning it into tg's zero-dose
-- immunity or SS14's 1% pass.
return {
    id = "rad_suit",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.rad_suit.name",
    name = "radiation suit",
    sprite = "rad_suit",
    worn_sprite = "worn_rad_suit",
    inhand_sprite = { "held_rad_suit_l", "held_rad_suit_r" },
    pickup_sound = "cloth_pickup",
    drop_sound = "cloth_drop",
    slot = "suit",
    covers_slots = { "suit" },
    conceals = { "uniform" },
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
        flavor = "A heavy lead-impregnated suit built for radiological work. "
            .. "The label reads: 'Made with lead. Please do not consume insulation.'",
    },
}
