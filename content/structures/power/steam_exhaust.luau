local gas_turbine = require("@lib/power/gas_turbine")
local gas_turbine_wrench = require("@lib/power/gas_turbine_wrench")
local turbine_layers = require("@lib/power/turbine_layers")

-- The Rankine steam turbine's exhaust hood: expels spent steam and condensate
-- into the condenser chamber ahead of it, extracting electrical work directly
-- from the steam's enthalpy so First and Second Law conservation hold.
return {
    id = "steam_exhaust",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.steam_exhaust.name",
    name = "steam turbine exhaust",
    sprite = "turbine_exhaust_closed_s",
    category = "power",
    script = "steam_exhaust",
    examine = {
        flavor = "The finned exhaust hood of a Rankine steam turbine. Spent "
            .. "steam exits cooler and ready to condense back into feedwater.",
    },
    actions = { gas_turbine_wrench.turn_row() },
    occupancy = { "sealed_machine" },
    volume_ml = 1000000,
    states = gas_turbine.STATES,
    state_sprites = gas_turbine.state_sprites("exhaust"),
    scripted_states = gas_turbine.SCRIPTED_STATES,
    facings = gas_turbine.FACINGS,
    facing_sprites = gas_turbine.facing_sprites("exhaust"),
    appearance = { layers = turbine_layers.exhaust() },
    seats = { parts = { layout = "list", cap = 1 } },
    parts = { seat = "parts", slots = { "stator" } },
    transitions = gas_turbine.section_transitions("steam_exhaust"),
}
