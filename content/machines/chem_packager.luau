-- Dock and product controls; fixtures/chem_packager.luau owns operations.
-- See docs/PETROCHEMISTRY.md and docs/CHEMISTRY.md.
-- tg: code/modules/reagents/chemistry/machinery/chem_master.dm:3-8.
local dock = require("@lib/dock")
local native_panel = require("@lib/native_panel")

return {
    id = "chem_packager",
    category = "chemistry/machines",
    entity_class = "installed",
    actions = { dock.action(), native_panel.action({ tags = { "vessel" } }) },
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.chem_packager.name",
    name = "chem packager",
    sprite = "chem_packager",
    examine = {
        flavor = "A hopper over a slotted extruder, with a tray at the "
            .. "bottom for what comes out. It only knows one shape.",
    },
    occupancy = { "machine" },
    corded = true,
    seats = { dock = { shows = true, accepts = { tags = { "vessel" } } } },
    chem = {
        seat = "dock",
        device = "slot",
    },
    ui = {
        modules = { "dock" },
        opens_on_click = false,
    },
    -- Its own file: a packager is not a vending machine and must never
    -- learn to be one.
    script = "chem_packager",
}
