-- A powered paper copier. Resource quantities and the source sheet are
-- native machine state; the fixture only names the player-facing actions.
-- tg code/modules/paperwork/photocopier.dm:60-65, :140-152, :281-379.
local printing = require("@lib/printing")

return {
    id = "photocopier",
    category = "office/machines",
    entity_class = "installed",
    actions = printing.actions(),
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.photocopier.name",
    name = "photocopier",
    sprite = "photocopier",
    occupancy = { "machine" },
    corded = true,
    seats = { drive = { accepts = { tags = { "paper" } }, lockable = true } },
    drive = { seat = "drive" },
    resources = {
        paper = { capacity = 30, initial = 30 },
        toner = { capacity = 30, initial = 30 },
    },
    script = "photocopier",
}
