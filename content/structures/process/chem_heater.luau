-- The reaction chamber: a hotplate with a thermostat and a slot for
-- one beaker. tg's `/obj/machinery/chem_heater` (chem_heater.dm).
--
-- ENERGY IS CONSERVED, which tg's is not. The element gives at most 1.5 kW
-- with a stock laser and bills what it gives. Cooling moves the heat into the
-- room's air, free down to room temperature and dearer the colder it goes.
--
-- Custody (`dock`), power (`dock.powered`), and socket scaling (`parts.scale`)
-- are engine primitives; `fixtures/chem_heater.luau` + `lib/dock_panel.luau`
-- drive the thermostat loop, loaded sprite field, and laser shielding rule.
--
-- THE COEFFICIENT IS THE LASER. tg's `RefreshParts` sets
-- `heater_coefficient = 0.1` and multiplies it by the tier of the one
-- micro-laser its board asked for (chem_heater.dm:86-90). `0.05` on the
-- type (chem_heater.dm:17) is what an UNASSEMBLED chamber has, which is
-- the floor of the clamp below; 0.4 is what tg's own debug chamber
-- calls upgraded (chem_heater.dm:390), which is the ceiling.
--
-- So `coeff` here is the plain built machine and `parts.scale` is the
-- rest of tg's line: base times the efficiency of what is in the
-- socket. On this pack's ladder (lib/stock_parts.luau) a tier-four
-- laser is worth 3.0, so the best chamber runs at 0.3 -- short of tg's
-- 0.4, because tg multiplies by the RATING (1/2/3/4) while this pack's
-- efficiencies climb more gently. Two thirds of the way up tg's range
-- for the last rung of the ladder is the trade that ladder is tuned for.
local assembly = require("@lib/assembly")
local dock = require("@lib/dock")
local dock_panel = require("@lib/dock_panel")

return {
    id = "chem_heater",
    category = "chemistry/machines",
    entity_class = "installed",
    actions = { dock.action(), dock_panel.open_action() },
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.chem_heater.name",
    name = "reaction chamber",
    sprite = "chem_heater",
    -- Worn over the empty cradle while a vessel is docked.
    appearance = { layers = { "chem_heater_loaded" } },
    -- What the SOCKET is worth is the one thing about this chamber that
    -- is not mechanism, so it is the one thing this file hands to a
    -- script (fixtures/chem_heater.luau).
    script = "chem_heater",
    properties = dock_panel.properties("thermostat", { parts = true }),
    examine = {
        flavor = "A hotplate with a dial and a cradle for one vessel. It "
            .. "holds a temperature steadier than any hand over a flame.",
    },
    occupancy = { "machine" },
    corded = true,
    -- The element's load, set while it works; it throws no light.
    light = { range = 1, power = 0, watts = 1500, enabled = false },
    -- AND BACK APART. tg gives every machine the same two rungs
    -- generically: a screwdriver opens the maintenance panel
    -- (`default_deconstruction_screwdriver`, _machinery.dm:1049) and a
    -- crowbar takes it apart behind the open panel
    -- (`default_deconstruction_crowbar`, :912). Both are instant there,
    -- so neither names a `secs` here.
    --
    -- What is left standing is a bare frame, with the board, the pane, the
    -- frame's five coils and whatever the socket held beside it.
    states = assembly.MACHINE_STATES,
    transitions = assembly.structure_disassembly({
        ["machine_board.chem_heater"] = 1,
        cable_coil = 5,
        glass = 1,
    }),
    seats = { dock = { shows = true, accepts = { tags = { "vessel" } } }, parts = { layout = "list", cap = 1 } },
    dock = { seat = "dock" },
    -- One socket, because tg's board asks for one micro-laser
    -- (machine_circuitboards.dm:807-809). The clamp is tg's own pair of
    -- bookends, so no ladder a pack ships can drive this chamber outside
    -- the range tg's own numbers describe.
    parts = {
        seat = "parts",
        slots = { "laser" },
        scale = {
            coeff = { by = "laser", law = "multiply", clamp = { 0.05, 0.4 } },
        },
        -- OURS, not tg's: tg's chamber does not care what room it is
        -- standing in. A hotplate holding a beaker to a dial is a
        -- thermostat working against its surroundings, and a chamber
        -- in a burning maintenance shaft should be worse at it than
        -- one on the bench. A fifth of a percent per kelvin is gentle
        -- on purpose -- forty kelvin off the mark is worth about a
        -- tenth of the machine -- and the floor is what stops a fire
        -- from turning a chamber into an ornament.
        --
        -- The rung at which a laser stops caring is the script's
        -- (fixtures/chem_heater.luau), because "a better part carries
        -- its own shielding" is a judgment about parts and not a
        -- number the physics needs.
        environment = {
            temperature = { ideal_k = 293.15, loss_per_k = 0.002, floor = 0.2 },
        },
    },
}
