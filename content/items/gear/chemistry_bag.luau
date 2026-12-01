local physical_profiles = require("@lib/physical_profiles")
-- tg's chemistry bag is a belt container for pills, patches and vessels
-- (code/game/objects/items/storage/bags.dm:429-436; its accepted roster
-- is code/datums/storage/subtypes/bags.dm:142-158). TfS containers do
-- not yet filter insertions, but the belt slot and seven usable pockets
-- preserve the implemented parts of that contract.
return {
    id = "chemistry_bag",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.chemistry_bag.name",
    name = "chemistry bag",
    sprite = "chemistry_bag",
    slot = "belt",
    storage = { seat = "storage" },
    seats = { storage = { layout = "list", cap = 7 } },
}
