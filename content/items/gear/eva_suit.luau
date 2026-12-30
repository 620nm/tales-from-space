local physical_profiles = require("@lib/physical_profiles")
-- The suit the station keeps by the way out: sealed, unglamorous, and
-- the only thing on board that lets a crewman work outside the hull.
-- Pair it with a tank and the two halves of surviving vacuum are
-- covered -- the suit keeps the pressure on the skin, the tank keeps
-- the oxygen going in, and NEITHER does the other's job. A tank alone
-- in a vacuum stops you suffocating while the vacuum still takes you
-- apart, which is tg's division and the whole reason both exist.
--
-- tg: /obj/item/clothing/suit/space/eva (code/modules/clothing/
-- spacesuits/softsuit.dm:30-33), and the STOPSPRESSUREDAMAGE its
-- /obj/item/clothing/suit/space parent carries
-- (_spacesuits.dm:80-101) -- here the `pressure_proof` flag, which the
-- engine refuses on any slot this pack has not declared `seals = true`
-- -- which is the suit slot in content/part_tree.luau.
--
-- It also keeps nine tenths of the body's heat in and the air's out, which
-- stands in for tg's SPACE_SUIT_MIN_TEMP_PROTECT and MAX
-- (_spacesuits.dm:91-94): a wearer holds 37 C in any air the station meets.
--
-- What is deliberately NOT here: tg's slowdown, armor and helmet
-- requirement. There is no prototype field for any of
-- them, and inventing one to hold a number nothing reads would be a
-- knob rather than a feature. When those systems land, this file grows
-- the line they need.
--
-- Handled like a helmet rather than like cloth, which is tg's own
-- choice for space suits (_spacesuits.dm:33-34) rather than the
-- cloth pair its plain-suit parent uses.
return {
    id = "eva_suit",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.eva_suit.name",
    name = "EVA suit",
    sprite = "eva_suit",
    inhand_sprite = { "held_eva_suit_l", "held_eva_suit_r" },
    pickup_sound = "helmet_pickup",
    drop_sound = "helmet_drop",
    slot = "suit",
    covers_slots = { "suit" },
    -- Honest real-mass multilayer thermal micrometeoroid garment (~2 kg/m2
    -- ortho-fabric cloth, ~3 kg/m2 polymer bladder/Mylar, ~2 kg/m2 aluminium
    -- fittings/vapor barrier): stops alpha and beta over the suit's share and
    -- attenuates 1 MeV gamma by ~4.6% locally (~3.3% whole-body).
    shielding = {
        { material = "cloth", kg_per_m2 = 2.0 },
        { material = "plastic", kg_per_m2 = 3.0 },
        { material = "aluminium", kg_per_m2 = 2.0 },
    },
    -- Nine times a bare body's own 3 m2 K/W (lib/medical/body_heat.luau).
    insulation_m2k_per_w = 27,
    worn_sprite = "worn_eva_suit",
    hint_tags = { "sealed_suit" },
    -- Worn over the top of everything, so the jumpsuit underneath is
    -- out of reach until the suit comes off: tg's HIDEJUMPSUIT, on the
    -- same /obj/item/clothing/suit/space parent
    -- (_spacesuits.dm:100). A concealed slot is omitted from
    -- `sim.body.worn_view` and the pack strip panel (`content/lib/strip.luau`).
    -- tg hides gloves and shoes on the same line; this pack declares neither
    -- slot, so the uniform is the whole of it.
    conceals = { "uniform" },
}
