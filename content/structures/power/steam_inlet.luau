local gas_turbine = require("@lib/power/gas_turbine")
local gas_turbine_wrench = require("@lib/power/gas_turbine_wrench")
local turbine_layers = require("@lib/power/turbine_layers")

-- The Rankine steam turbine's intake section: admits superheated or saturated
-- water vapor from the intake tile ahead of the core shaft. Shares the
-- three-section assembly, panel, and wrench rules with the gas turbine, while
-- running pure steam thermodynamics (lib/power/steam_turbine_turns.luau).
return {
    id = "steam_inlet",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.steam_inlet.name",
    name = "steam turbine inlet",
    sprite = "turbine_inlet_closed_s",
    category = "power",
    script = "steam_inlet",
    examine = {
        flavor = "The brass steam chest of a Rankine turbine. Its governor "
            .. "throttle admits hot water vapor into the high-pressure stage.",
    },
    actions = { gas_turbine_wrench.turn_row() },
    occupancy = { "sealed_machine" },
    volume_ml = 1000000,
    states = gas_turbine.STATES,
    state_sprites = gas_turbine.state_sprites("inlet"),
    scripted_states = gas_turbine.SCRIPTED_STATES,
    facings = gas_turbine.FACINGS,
    facing_sprites = gas_turbine.facing_sprites("inlet"),
    appearance = { layers = turbine_layers.inlet() },
    seats = { parts = { layout = "list", cap = 1 } },
    parts = { seat = "parts", slots = { "compressor" } },
    transitions = gas_turbine.section_transitions("steam_inlet"),
}
