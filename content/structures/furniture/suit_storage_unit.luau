local action_rules = require("@lib/action_rules")
local ui_label = require("@lib/ui_label")

-- tg's suit storage unit (code/game/machinery/suit_storage_unit.dm:3-61): a
-- cabinet with one place each for a suit, a helmet, a mask and a spare item,
-- all four on show while it stands open. Unlike a closet it never spills:
-- opening it leaves everything in its place, and
-- fixtures/suit_storage_unit.luau moves one thing at a time. Its door is a
-- picture and a lid on what is inside: it changes nothing else, where tg's
-- open unit can be walked through (:9).
--
-- Corded, it charges the cells of what it holds, door open or shut
-- (:551-566).
--
-- NOT PORTED: the UV cycle, the lock, the card reader and climbing in
-- (suit_storage_unit.dm:37-61,362-420).
local CLOSED = "closed"
local OPEN = "open"
local OPEN_EMPTY = "open_empty"

-- The four places, and what a new unit holds in the first two.
local function slots(suit: string?, helmet: string?): { [string]: { seat: string, stock: string? } }
    return {
        suit = { seat = "suit", stock = suit },
        helmet = { seat = "helmet", stock = helmet },
        mask = { seat = "mask" },
        storage = { seat = "storage" },
    }
end

local STANDING_OPEN: action_rules.Selector = {
    any = {
        action_rules.fact("target.state", OPEN),
        action_rules.fact("target.state", OPEN_EMPTY),
    },
}

return {
    id = "suit_storage_unit",
    entity_class = "installed",
    script = "suit_storage_unit",
    visual_layer = "low_object",
    name_label = "lunatic/tfs:entity.suit_storage_unit.name",
    name = "suit storage unit",
    sprite = "suit_storage_unit",
    occupancy = { "structure" },
    energy_network = "power",
    corded = true,
    -- The charger's load, on while it works; it throws no light. tg's
    -- `final_charge_rate`: a quarter of STANDARD_CELL_RATE
    -- (suit_storage_unit.dm:60-62, code/__DEFINES/power.dm:27).
    light = { range = 1, power = 0, watts = 2500, enabled = false },
    states = { CLOSED, OPEN, OPEN_EMPTY },
    -- Heavy upright steel suit cabinet (~6 mm steel, 7870 kg/m3); open door exposes front face.
    shielding = { { material = "steel", kg_per_m2 = 47 } },
    state_shielding = {
        [OPEN] = { { material = "steel", kg_per_m2 = 16 } },
        [OPEN_EMPTY] = { { material = "steel", kg_per_m2 = 16 } },
    },
    state_sprites = {
        [OPEN] = "suit_storage_unit_open",
        [OPEN_EMPTY] = "suit_storage_unit_open",
    },
    -- tg's overlays, in its order (suit_storage_unit.dm:229-238).
    appearance = {
        layers = {
            "suit_storage_unit_suit",
            "suit_storage_unit_suit_hea",
            "suit_storage_unit_helmet",
            "suit_storage_unit_helmet_hea",
            "suit_storage_unit_storage",
        },
    },
    seats = {
        suit = { accepts = { tags = { "sealed_suit" } } },
        helmet = { accepts = { tags = { "sealed_helmet" } } },
        mask = { accepts = { tags = { "breathing_mask" } } },
        storage = { accepts = { tags = { "gas_tank" } } },
    },
    slots = slots(nil, nil),
    gestures = { "secondary" },
    interaction_labels = {
        secondary = {
            label = "lunatic/tfs:action.open",
            states = {
                [OPEN] = "lunatic/tfs:action.close",
                [OPEN_EMPTY] = "lunatic/tfs:action.close",
            },
        },
    },
    actions = {
        {
            id = "shut",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.suit_storage_unit.take",
            target = action_rules.fact("target.state", CLOSED),
            refuse = {
                {
                    when = action_rules.fact("target.state", CLOSED),
                    label = ui_label.pack("lunatic/tfs:fixtures.suit_storage_unit.shut"),
                },
            },
        },
        {
            id = "store",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.suit_storage_unit.store",
            target = STANDING_OPEN,
            held = {
                any = {
                    action_rules.fact("held.tag", "sealed_suit"),
                    action_rules.fact("held.tag", "sealed_helmet"),
                    action_rules.fact("held.tag", "breathing_mask"),
                    action_rules.fact("held.tag", "gas_tank"),
                },
            },
            uses_held = true,
        },
        {
            id = "take",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.suit_storage_unit.take",
            target = action_rules.fact("target.state", OPEN),
            held = action_rules.fact("held.present", false),
        },
    },
    examine = { flavor = "An upright cabinet made to hold a sealed suit and what goes with it." },
    variants = {
        hea = {
            name_label = "lunatic/tfs:entity.suit_storage_unit.hea.name",
            name = "HEA suit storage unit",
            slots = slots("hea_suit", "hea_helmet"),
        },
    },
}
