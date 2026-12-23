-- One-sheet fax endpoint. The network service directory is native; this
-- declaration supplies the endpoint socket and names the script bridge.
-- tg code/modules/paperwork/fax.dm:222-237, :294-351, :406-428.
local printing = require("@lib/printing")

return {
    id = "fax",
    category = "office/machines",
    entity_class = "installed",
    actions = printing.actions(),
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.fax.name",
    name = "fax machine",
    sprite = "fax",
    occupancy = { "machine" },
    corded = true,
    seats = {
        drive = { accepts = { tags = { "paper" } }, lockable = true },
        parts = { layout = "list", cap = 1 },
    },
    drive = { seat = "drive" },
    resources = {
        paper = { capacity = 30, initial = 30 },
        toner = { capacity = 30, initial = 30 },
    },
    parts = { seat = "parts", slots = { "device_link" } },
    link = { role = "endpoint", auto_join = "nearest", class = "fax", socket = "device_link" },
    -- The pack provider owns the endpoint window; the native link module
    -- remains available to the generic machine contract without stealing the
    -- click from the provider.
    ui = {
        modules = { "link" },
        opens_on_click = false,
    },
    script = "fax",
}
