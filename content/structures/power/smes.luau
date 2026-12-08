-- The superconducting bank: what a station charges when it has surplus
-- and drains when it does not.
--
-- A map may tell one what each cable layer is for, which is how a bank
-- standing on the backbone still FEEDS it rather than only drinking
-- from it:
--
--   (3, 22, "smes", { "l2": "bidirectional" })
--
-- ...and may mark one inexhaustible, which is tg's
-- /obj/machinery/power/smes/magical -- a bank that "generates power out
-- of thin air" (smes.dm). Disclosed in the window, so no engineer is
-- ever surprised by a meter that will not move.
return {
    id = "smes",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    default_props = { l1 = "output", l2 = "input", l3 = "output" },
    name_label = "lunatic/tfs:entity.smes.name",
    name = "power storage unit",
    sprite = "smes",
    script = "smes",
    actions = {
        {
            id = "view_interface",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
        },
    },
    properties = {
        ["store.charge_j"] = { read = { "panel", "script" } },
        ["store.capacity_j"] = { read = { "panel", "script" } },
        ["store.level"] = { read = { "panel", "script" } },
        ["store.state"] = { read = { "panel", "script" } },
        ["store.unlimited"] = { read = { "panel", "script" } },
        ["store.took"] = { read = { "panel", "script" } },
        ["store.gave"] = { read = { "panel", "script" } },
        ["store.fed"] = { read = { "panel", "script" } },
        ["store.on_reserve"] = { read = { "panel", "script" } },
        input_on = { read = { "panel", "script" }, write = { "script" } },
        output_on = { read = { "panel", "script" }, write = { "script" } },
        input_limit_w = { read = { "panel", "script" }, write = { "script" } },
        output_limit_w = { read = { "panel", "script" }, write = { "script" } },
        ports = { read = { "panel", "script" } },
        ["ports.0.0.mode"] = { read = { "panel", "script" }, write = { "script" } },
        ["ports.0.1.mode"] = { read = { "panel", "script" }, write = { "script" } },
        ["ports.0.2.mode"] = { read = { "panel", "script" }, write = { "script" } },
    },
    -- FIVE PLAIN BATTERIES, 1 MJ each (power.dm:32, battery.dm:17),
    -- spawning full. tg's board takes five (machine_circuitboards.dm:374)
    -- but ships them high-capacity and empty, 50 MJ holding nothing
    -- (:376, battery.dm:35): a declared divergence (docs/POWER.md). In
    -- and out at tg's 200 kW caps (smes.dm:26, :37).
    -- The breakers start at those caps rather than tg's 50 kW
    -- (smes.dm:24, :35): the engine sets a throttle's level at its
    -- store's own cap (the engine's docs/power/panels.md).
    store = { capacity_j = 5000000, charge_w = 200000, discharge_w = 200000 },
    bridge = { throttles = true },
    -- tg's front panel (smes.dm:144-150): the output lamp, the input
    -- lamp, and a five-segment charge bar that shows nothing below a
    -- fifth and its last segment only when full (smes.dm:344-346).
    appearance = {
        indicators = {
            { source = "output_flow", off = "smes_out0", on = "smes_out1" },
            { source = "input_flow", off = "smes_in0", on = "smes_in1" },
            {
                source = "charge_level",
                bands = {
                    { at = 0.20, sprite = "smes_chg1" },
                    { at = 0.40, sprite = "smes_chg2" },
                    { at = 0.60, sprite = "smes_chg3" },
                    { at = 0.80, sprite = "smes_chg4" },
                    { at = 1.00, sprite = "smes_chg5" },
                },
            },
        },
    },
    category = "power",
    occupancy = { "machine" },
    examine = {
        flavor = "A cabinet of superconducting coils, cold to the touch, "
            .. "with a charge meter down one side.",
    },
}
