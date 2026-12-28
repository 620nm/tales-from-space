local physical_profiles = require("@lib/physical_profiles")
-- The medic's roll of surgical tools: a belt container filled at spawn.
-- Wears tg's /obj/item/storage/belt/medical (belt.dm:192-200; allowlist
-- datums/storage/subtypes/belts.dm:14-60) on the floor, waist and hands.
-- `show_contents = true` composes each surgical tool's first-party
-- `stowed_sprite` on the loose belt (diverging from tg's `content_overlays = FALSE`).
return {
    id = "surgical_kit",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.surgical_kit.name",
    name = "surgical kit",
    sprite = "surgical_kit",
    inhand_sprite = { "held_surgical_kit_l", "held_surgical_kit_r" },
    -- tg belt.dm:198-199.
    pickup_sound = "toolbelt_pickup",
    drop_sound = "toolbelt_drop",
    slot = "belt",
    worn_sprite = "worn_surgical_kit",
    storage = { seat = "storage" },
    seats = { storage = { layout = "list", cap = 8 } },
    show_contents = true,
    holds = {
        "scalpel",
        "hemostat",
        "retractor",
        "cautery",
        "circular_saw",
        "surgical_drill",
        "bone_gel",
        "suture",
    },
}
