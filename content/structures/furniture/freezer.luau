-- Tg's freezer inherits the crate mechanics but has its own name, description
-- and art (`code/game/objects/structures/crates_lockers/crates.dm:1-18,254-260`).
local closet_data = require("@lib/closets/data")
local closet_rows = require("@lib/closets/rows")

return {
    id = "freezer",
    entity_class = "installed",
    script = "freezer",
    visual_layer = "low_object",
    energy_network = "power",
    corded = true,
    name_label = "lunatic/tfs:entity.freezer.name",
    name = "freezer",
    sprite = "freezer",
    occupancy = { "structure" },
    -- Pack judgment: a movable freezer uses the crate's heavy-body profile.
    motion_response = {
        mass = 50.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.45,
        public_contacts = true,
    },
    states = { "closed", "open" },
    -- Insulated refrigerated steel cabinet (~5 mm steel + polymer foam liner).
    shielding = {
        { material = "steel", kg_per_m2 = 39 },
        { material = "plastic", kg_per_m2 = 8 },
    },
    state_shielding = {
        open = {
            { material = "steel", kg_per_m2 = 14 },
            { material = "plastic", kg_per_m2 = 3 },
        },
    },
    state_sprites = { open = "freezer_open" },
    climbable = { elevation = 14 },
    gestures = { "alt_primary" },
    actions = closet_rows.actions(),
    interaction_labels = {
        alt_primary = { label = "lunatic/tfs:action.climb" },
    },
    loose = true,
    drag_slowdown = 0,
    seats = {
        contents = {
            layout = "list",
            cap = closet_data.item_capacity,
        },
    },
    container = {
        seat = "contents",
        body_capacity = closet_data.body_capacity,
        max_body_size = closet_data.max_body_size,
        occupant_speech = true,
        occupant_hearing = true,
        -- Tg shows an occupant the closet's insides (`closet_see_inside.dm:8-10,22-60`;
        -- `code/game/objects/structures/crates_lockers/closets.dm:101,155`).
        occupant_sight = true,
        closed = "closed",
        open = "open",
        open_sound = "crate_open",
        close_sound = "crate_close",
        stock = {},
    },
    -- A welded closet stays shut until unwelded or broken out of
    -- (`closets.dm:1085-1118,1141-1146`).
    latches = { { id = "welded", holds = true } },
    -- Tg's freezer description uses the native examine flavor field.
    examine = { flavor = "A freezer." },
    variants = {
        blood = {
            name = "blood freezer",
            name_label = "lunatic/tfs:entity.freezer.blood.name",
            examine = { flavor = "A freezer containing packs of blood." },
            container = {
                -- Tg creates this sequence in PopulateContents on first dump
                -- (`code/game/objects/structures/crates_lockers/crates.dm:280-297`,
                -- `code/game/objects/structures/crates_lockers/closets.dm:507-515`).
                -- Tg also stocks blood/lizard and blood/ethereal; TfS declares neither (`code/game/objects/structures/crates_lockers/crates.dm:293-294`).
                stock = {
                    { item = "blood_pack", count = 2 },
                    { item = "blood_pack.a_minus" },
                    { item = "blood_pack.b_minus" },
                    { item = "blood_pack.b_plus" },
                    { item = "blood_pack.o_minus" },
                    { item = "blood_pack.o_plus" },
                    { item = "blood_pack.random", count = 3 },
                    { item = "paper.blood_types" },
                },
            },
        },
    },
}
