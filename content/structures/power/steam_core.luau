local turbine = require("@lib/power/turbine")
local turbine_wrench = require("@lib/power/turbine_wrench")
local turbine_layers = require("@lib/power/turbine_layers")

-- The Rankine steam turbine's middle section and generator hub: links the
-- steam inlet and steam exhaust into one line, advertises `turbine.control`
-- on the device network for the turbine computer, and feeds electrical watts
-- onto the power cable under it while expanding water vapor.
return {
    id = "steam_core",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    output_w = 0,
    properties = {
        output_w = { read = { "script" }, write = { "script" } },
    },
    name_label = "lunatic/tfs:entity.steam_core.name",
    name = "steam turbine core",
    sprite = "turbine_core_closed_w",
    category = "power",
    script = "steam_core",
    examine = {
        flavor = "The copper-wound rotor and generator housing of a Rankine "
            .. "steam turbine. Only hot water vapor expanding into a cool "
            .. "condenser can turn its shaft.",
    },
    actions = { turbine.check_line_row(), turbine_wrench.turn_row() },
    occupancy = { "sealed_machine" },
    volume_ml = 1000000,
    states = turbine.STATES,
    state_sprites = turbine.state_sprites("core"),
    scripted_states = turbine.SCRIPTED_STATES,
    facings = turbine.FACINGS,
    facing_sprites = turbine.facing_sprites("core"),
    appearance = { layers = turbine_layers.core() },
    seats = { parts = { layout = "list", cap = 1 } },
    parts = { seat = "parts", slots = { "rotor" } },
    link = { device_link_interface = true, role = "endpoint", class = "turbine" },
    placement = {
        running = {
            field = turbine.STARTS_RUNNING,
            kind = "flag",
            default = false,
            label = "lunatic/tfs:editor.steam_core.running",
        },
    },
    transitions = turbine.section_transitions("steam_core"),
}
