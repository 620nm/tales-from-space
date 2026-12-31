-- The station's research console: discovers a research core on its own
-- device network and opens the scripted `research_console` window
-- (lib/research/console.luau). The Research Director unlocks nodes
-- directly; crew with science access may inspect the tree.
--
-- tg: `/obj/machinery/computer/rdconsole`
-- (`code/modules/research/rdconsole.dm:18-35`). Because
-- `programming_terminal` already uses tg's `rd_key` + `rdcomp` picture
-- (`assets/sprites/74-files.ron`), this console wears `teleport_key` +
-- `mecha` (`assets/sprites/73-network.ron`).
local assembly = require("@lib/assembly")

return {
    id = "research_console",
    category = "computers",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.research_console.name",
    name = "research console",
    sprite = "research_console",
    facings = { "south", "north", "east", "west" },
    facing_sprites = {
        south = "research_console",
        north = "research_console_n",
        east = "research_console_e",
        west = "research_console_w",
    },
    appearance = {
        layers = {
            "research_console_off",
            "research_console_off_n",
            "research_console_off_e",
            "research_console_off_w",
        },
    },
    script = "research_console",
    examine = {
        flavor = "A research terminal wired into the station's device network "
            .. "for inspecting the unlock tree and authorizing breakthroughs.",
    },
    actions = {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
            held = { fact = "held.present", value = "false" },
        },
    },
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
