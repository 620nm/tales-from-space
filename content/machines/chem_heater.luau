-- The reaction chamber: a hotplate with a thermostat and a slot for
-- one beaker. tg's `/obj/machinery/chem_heater` (chem_heater.dm).
--
-- Almost no script. Everything this machine DOES is mechanism — a
-- vessel goes in, a dial says how hot, the element works towards it —
-- and mechanism is the engine's (AGENTS.md's boundary test). What is
-- content is the whole of this file: what it is called, what it looks
-- like with and without something in it, where its dial opens and how
-- hard it drives. The one verb it owns is what its socket is WORTH,
-- which is a judgment rather than an arithmetic, and that lives in
-- `fixtures/chem_heater.luau`.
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
local native_panel = require("@lib/native_panel")

return {
    id = "chem_heater",
    category = "chemistry/machines",
    entity_class = "installed",
    actions = {
        dock.action(),
        native_panel.action({
            protos = { "screwdriver", "crowbar", "part_replacer" },
            tags = { "vessel" },
        }),
    },
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.chem_heater.name",
    name = "reaction chamber",
    sprite = "chem_heater",
    -- What the SOCKET is worth is the one thing about this chamber that
    -- is not mechanism, so it is the one thing this file hands to a
    -- script (fixtures/chem_heater.luau).
    script = "chem_heater",
    ui = { modules = { "thermostat_dock" }, opens_on_click = false },
    properties = native_panel.parts_properties(),
    sounds = { toggle = "click" },
    examine = {
        flavor = "A hotplate with a dial and a cradle for one vessel. It "
            .. "holds a temperature steadier than any hand over a flame.",
    },
    occupancy = { "machine" },
    corded = true,
    -- AND BACK APART. tg gives every machine the same two rungs
    -- generically: a screwdriver opens the maintenance panel
    -- (`default_deconstruction_screwdriver`, _machinery.dm:1049) and a
    -- crowbar takes it apart behind the open panel
    -- (`default_deconstruction_crowbar`, :912). Both are instant there,
    -- so neither names a `secs` here.
    --
    -- What is left standing is the assembly it was screwed together
    -- from, in the state that holds a board and its parts -- so the
    -- board and everything in the sockets come back out of the frame's
    -- own crowbar, at the tiers that are actually fitted
    -- (docs/construction/parts.md).
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
    seats = { dock = { shows = true, accepts = { tags = { "vessel" } } }, parts = { layout = "list", cap = 1 } },
    chem = {
        seat = "dock",
        device = "thermostat",
        -- tg's `target_temperature = 300` (chem_heater.dm:14): a shade
        -- over room temperature, so a chamber switched on with nobody
        -- watching does nearly nothing.
        target_k = 300,
        coeff = 0.1,
        -- Ours, not tg's — tg writes the setpoint straight off the
        -- interface with no ceiling at all (chem_heater.dm:242-245).
        -- A thousand kelvin covers every temperature window in the
        -- reaction registry with room to spare.
        max_k = 1000,
        sprite_loaded = "chem_heater_loaded",
    },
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
    variants = {
        -- tg's `/fullupgrade` boards ship a frame stocked with tier
        -- fours (machine_circuitboards.dm:766-773). There is no such
        -- board here -- a lathe would print it -- so the upgraded
        -- chamber is a preconfiguration a map may place, and its tier is
        -- exactly the placement key a mapper could have written by hand
        -- (docs/MAP-PROPERTIES.md).
        fullupgrade = {
            name_label = "lunatic/tfs:entity.chem_heater.fullupgrade.name",
            name = "reaction chamber (upgraded)",
            props = { laser_1 = "4" },
        },
    },
}
