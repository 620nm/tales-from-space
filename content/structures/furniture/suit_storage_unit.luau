local action_rules = require("@lib/action_rules")
-- tg's suit storage unit (code/game/machinery/suit_storage_unit.dm:3-61): a
-- cabinet with one place each for a suit, a helmet, a mask and a spare item,
-- all four on show while it stands open. Unlike a closet it never spills:
-- opening it leaves everything in its place, and
-- fixtures/suit_storage_unit.luau moves one thing at a time.
--
-- NOT PORTED: the UV cycle, the lock, its power draw and cell charging, the
-- card reader and climbing in (suit_storage_unit.dm:37-61,362-420).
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
    -- Open it stands clear, as tg's drops its density
    -- (suit_storage_unit.dm:9).
    state_occupancy = { [OPEN] = {}, [OPEN_EMPTY] = {} },
    states = { CLOSED, OPEN, OPEN_EMPTY },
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
    gestures = { "alt_primary" },
    interaction_labels = { alt_primary = { label = "lunatic/tfs:action.close" } },
    actions = {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.open",
            target = action_rules.fact("target.state", CLOSED),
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
        {
            id = "close_empty",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.close",
            target = action_rules.fact("target.state", OPEN_EMPTY),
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
