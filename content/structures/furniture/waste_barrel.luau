-- Sealed 200 L steel radiological waste drum holding radioactive sludge
-- (`tritiated_water` + `water` + solid `radium` dust). Intact, its 10 mm steel
-- wall stops all alpha/beta emission and attenuates internal radium gamma;
-- breaching it with a crowbar, lit welder, or melee strike collapses the drum
-- to `broken`, drops shielding to zero, spills internal sludge and dust onto
-- the floor tile, and coats the drum exterior in a conserved surface film
-- (`content/lib/radiation/uranium_and_leak.luau`).
local ui_label = require("@lib/ui_label")

local INTACT = { fact = "target.state", value = "intact" }
local BROKEN = { fact = "target.state", value = "broken" }
local EMPTY_HAND = { fact = "held.present", value = "false" }
local CROWBAR = { fact = "held.proto", value = "crowbar" }
local WELDER = { fact = "held.proto", value = "welder" }
local UNLIT_WELDER = {
    all = {
        WELDER,
        { ["not"] = { fact = "held.state", value = "lit" } },
    },
}
local WELDER_UNLIT_LABEL = ui_label.pack("lunatic/tfs:lib.radiation.uranium.welder_unlit")

return {
    id = "waste_barrel",
    entity_class = "installed",
    visual_layer = "low_object",
    name_label = "lunatic/tfs:entity.waste_barrel.name",
    name = "radioactive waste barrel",
    sprite = "waste_barrel_intact",
    script = "waste_barrel",
    occupancy = { "structure" },
    -- Once ruptured, the split drum collapses so crew can step into the spilled
    -- sludge and track contamination across adjacent tiles.
    state_occupancy = { broken = {} },
    motion_response = {
        mass = 120.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.42,
        public_contacts = true,
    },
    states = { "intact", "broken" },
    palette_states = { "intact", "broken" },
    state_sprites = {
        intact = "waste_barrel_intact",
        broken = "waste_barrel_broken",
    },
    -- 200 L sealed drum holding ~2.16 L of radioactive liquid sludge and solid radium dust.
    volume_ml = 200000,
    contents = {
        { substance = "water", mol = 100.0 },
        { substance = "tritiated_water", mol = 20.0 },
        { substance = "radium:solid", mol = 0.01 },
    },
    -- 10 mm heavy sealed steel drum wall (7870 kg/m3 * 0.010 m = 78.7 kg/m2):
    -- stops 100% of internal alpha/beta and cuts 1 MeV gamma by ~38%.
    shielding = { { material = "steel", kg_per_m2 = 79 } },
    state_shielding = { broken = {} },
    actions = {
        {
            id = "breach_barrel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.breach_barrel",
            visible = INTACT,
            target = INTACT,
            held = { any = { CROWBAR, WELDER } },
            uses_held = true,
            refuse = {
                { when = UNLIT_WELDER, label = WELDER_UNLIT_LABEL },
            },
        },
        {
            id = "check_barrel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.check_barrel",
            visible = INTACT,
            target = INTACT,
            held = EMPTY_HAND,
        },
        {
            id = "inspect_spill",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.inspect_spill",
            visible = BROKEN,
            target = BROKEN,
            held = EMPTY_HAND,
        },
    },
    examine = {
        flavor = "A heavy yellow-striped 200 L steel drum stenciled with "
            .. "trefoil radiation warnings. Sealed drums hold radiological "
            .. "sludge safely; a breached drum spills contaminated liquid and "
            .. "dust across the deck.",
    },
}
