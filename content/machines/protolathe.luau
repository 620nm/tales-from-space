-- Station research protolathe: fabricates Tier 1-4 stock parts for free,
-- offering Tier 1 standalone and unlocking Tiers 2-4 from the linked
-- `research_core` via addressed `research.core` `query_unlocked` queries
-- (`lib/research/protolathe.luau`, `lib/research/designs.luau`).
--
-- tg: `/obj/machinery/rnd/production/protolathe`
-- (`code/modules/research/machinery/protolathe.dm:1-26`). Art states come from
-- `icons/obj/machines/research.dmi` (`protolathe`, `protolathe_n`,
-- `protolathe_t`), baked in `assets/sprites/72-stock-parts.ron`.
local assembly = require("@lib/assembly")

return {
    id = "protolathe",
    category = "fabrication",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    load_class = "equipment",
    draw_w = 50,
    name_label = "lunatic/tfs:entity.protolathe.name",
    name = "protolathe",
    sprite = "protolathe",
    appearance = {
        layers = {
            "protolathe_n",
            "protolathe_t",
        },
    },
    properties = {
        draw_w = { read = { "panel", "script" }, write = { "script" } },
    },
    script = "protolathe",
    examine = {
        flavor = "A research protolathe wired into the station's device network "
            .. "for fabricating stock machine components from unlocked designs.",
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
