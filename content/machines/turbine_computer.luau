-- The steam turbine's control console. tg's `/obj/machinery/computer/
-- turbine_computer` (code/modules/power/turbine/turbine_computer.dm) is
-- linked by a multitool carrying a core rotor in its buffer (:24-37);
-- here the console and the rotor are device-network endpoints joined to
-- the same hub, and the window itself picks which working turbine on
-- that hub it drives, over the rotor's `turbine.control` service
-- (lib/power/turbine_service.luau). An empty hand opens tg's window
-- (:50-119): the chosen rotor's speed, output, integrity and limits, the
-- power switch and the intake valve (lib/power/turbine_console.luau,
-- ui/documents-turbine.ts).
--
-- tg builds consoles on a computer frame finished with two glass panels
-- (code/game/machinery/computer/buildandrepair.dm:18,92); this pack has one
-- frame grammar, so the glass rides the board (items/electronics/
-- machine_board.luau) as the programming terminal's does.
local assembly = require("@lib/assembly")

return {
    id = "turbine_computer",
    category = "computers",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.turbine_computer.name",
    name = "turbine control computer",
    sprite = "turbine_computer",
    facings = { "south", "north", "east", "west" },
    facing_sprites = {
        south = "turbine_computer",
        north = "turbine_computer_n",
        east = "turbine_computer_e",
        west = "turbine_computer_w",
    },
    script = "turbine_computer",
    -- tg's desc is turbine_computer.dm:3; this is the pack's own line.
    examine = {
        flavor = "A console for running a turbine from somewhere it cannot reach you.",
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
    -- Its own interface, the rotor's answer: joined to the same hub as a
    -- working rotor, the window may link to it and drive it.
    link = { device_link_interface = true, role = "endpoint", auto_join = "wire", class = "turbine" },
    -- tg's two generic rungs (`default_deconstruction_screwdriver`,
    -- _machinery.dm:1049; `default_deconstruction_crowbar`, :912), both
    -- instant; the frame stands up holding the board (the engine's
    -- docs/construction/parts.md).
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
}
