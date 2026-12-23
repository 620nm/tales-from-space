-- Security camera monitoring console: copies tgstation's
-- `/obj/machinery/computer/security`
-- (../tgstation/code/game/machinery/computer/camera.dm). Discovers all live
-- `camera.feed` endpoints across the connected device network and serves the
-- downloadable `camera_monitor.app` laptop client.
local assembly = require("@lib/assembly")

return {
    id = "security_camera_console",
    category = "computers",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.security_camera_console.name",
    name = "security camera console",
    sprite = "security_camera_console",
    script = "security_camera_console",
    examine = {
        flavor = "A multi-feed terminal for monitoring security cameras across the connected network.",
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
        class = "camera_console",
        auto_join = "never",
    },
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
}
