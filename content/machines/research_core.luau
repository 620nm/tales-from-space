-- The station's research core: carries the station unlock tree and all
-- department point balances, and advertises its research service on the
-- device network (lib/research/core.luau). Destroying or deconstructing
-- the core loses every unlock and point stored on it.
--
-- tg: `/obj/machinery/rnd/server` (`code/modules/research/server.dm:14-60`).
-- State faces come from `icons/obj/machines/research.dmi` (`server`,
-- `server-on`, `server-off`, `server-nopower`, `server_t`), baked in
-- `assets/sprites/73-network.ron`.
local assembly = require("@lib/assembly")
local media_drive = require("@lib/media_drive")

return {
    id = "research_core",
    category = "computers",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.research_core.name",
    name = "research core",
    sprite = "research_core",
    appearance = {
        layers = {
            "research_core_on",
            "research_core_off",
            "research_core_nopower",
            "research_core_open",
        },
    },
    script = "research_core",
    actions = {
        media_drive.action("floppy"),
        media_drive.panel_action(),
    },
    examine = {
        flavor = "A shielded research mainframe carrying the station's unlock "
            .. "tree and point reserves. Taking it apart erases what it holds.",
    },
    seats = {
        drive = { accepts = { tags = { "floppy" } } },
    },
    drive = { seat = "drive", reads = { "rd" } },
    occupancy = { "machine" },
    corded = true,
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "wire",
        class = "research",
    },
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
}
