local gas_turbine = require("@lib/power/gas_turbine")
local gas_turbine_wrench = require("@lib/power/gas_turbine_wrench")

-- The gas turbine's output section: it expels the spent gas onto the tile
-- ahead of it. tg's `/obj/machinery/power/turbine/turbine_outlet`
-- (code/modules/power/turbine/turbine.dm:335-379).
--
-- Built on a machine frame from its board; its stator part is the one
-- socket and goes in at the frame, where tg fits it through the open
-- hatch afterwards (turbine.dm:249-274). A wrench turns it with the panel
-- open (lib/power/gas_turbine_wrench.luau), and only a wrench: it declares
-- no Alt+click turn, as tg's sections have none (_machinery.dm:1069-1077).
return {
    id = "turbine_outlet",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.turbine_outlet.name",
    name = "turbine outlet",
    sprite = "turbine_outlet_closed_s",
    category = "power",
    script = "turbine_outlet",
    -- tg's desc is turbine.dm:337; this is the pack's own line.
    examine = {
        flavor = "The exhaust end of a gas turbine. Spent gas leaves through it, "
            .. "colder than it came in.",
    },
    actions = { gas_turbine_wrench.turn_row() },
    dense = true,
    -- Sealed housing: wall carries the airtight seal the machine kind passes.
    occupancy = { "machine", "wall" },
    -- tg's sections stop air (`can_atmos_pass = ATMOS_PASS_DENSITY`,
    -- turbine.dm:10), so the intake and the exhaust stay apart.
    airtight = true,
    -- The stage's sealed body of gas, tg's 6000 L
    -- (`gas_theoretical_volume`, turbine.dm:350).
    volume_ml = 6000000,
    states = gas_turbine.STATES,
    state_sprites = {
        closed = "turbine_outlet_closed_s",
        open = "turbine_outlet_open_s",
        running = "turbine_outlet_running_s",
    },
    scripted_states = gas_turbine.SCRIPTED_STATES,
    facings = gas_turbine.FACINGS,
    facing_sprites = gas_turbine.facing_sprites("turbine_outlet"),
    parts = { slots = { "stator" } },
    transitions = gas_turbine.section_transitions("turbine_outlet"),
}
