-- A brass volumetric liquid pump: the liquid-phase counterpart to the
-- gas volumetric pump. Moves liquid between two pipe runs at `rate_lps`
-- liters a second while leaving gas and solid phases untouched.
--
-- Pumping incompressible liquid takes a fraction of the electrical work
-- required to compress gas (`watts = 800` at the 50 L/s dial ceiling,
-- 160 W at the stock 10 L/s setting). Above 9000 kPa outlet pressure or
-- when the outlet run's liquid fill headroom is full, the pump stops and
-- shows its fault lamp; a multitool defeats the pressure ceiling at the
-- cost of spilling a tenth of pumped liquid onto the deck.
local native_panel = require("@lib/native_panel")
local pipe_alternate = require("@lib/pipe_alternate")

return {
    id = "liquid_pump",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    energy_network = "power",
    load_class = "environment",
    name_label = "lunatic/tfs:entity.liquid_pump.name",
    name = "liquid pump",
    sprite = "liquid_pump_off_n",
    script = "liquid_pump",
    hint_tags = { "inline_pipe" },
    actions = {
        pipe_alternate.action("toggle_limiters", "lunatic/tfs:ui.affordance.toggle_limiters"),
        native_panel.action({ protos = { "wrench", "multitool", "rpd" } }),
    },
    properties = {
        on = { read = { "panel", "script" }, write = { "script" }, remote = true },
        rate_lps = { read = { "panel", "script" }, write = { "script" }, remote = true },
        overclocked = { read = { "panel", "script" }, write = { "script" } },
        in_kpa = { read = { "panel", "script" }, remote = true },
        out_kpa = { read = { "panel", "script" }, remote = true },
        powered = { read = { "panel", "script" }, remote = true },
        blocked = { read = { "panel", "script" }, remote = true },
        controller = { read = { "panel", "script" } },
    },
    sounds = { toggle = "click" },
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "nearest",
        class = "atmos",
    },
    occupancy = {},
    examine = {
        flavor = "A heavy brass impeller bolted into the line. Built to push "
            .. "condensed liquids against high boiler pressure without chewing up gas.",
    },
    states = { "off", "running", "fault" },
    facing_sprites = {
        off = {
            north = "liquid_pump_off_n",
            south = "liquid_pump_off_s",
            east = "liquid_pump_off_e",
            west = "liquid_pump_off_w",
        },
        running = {
            north = "liquid_pump_on_n",
            south = "liquid_pump_on_s",
            east = "liquid_pump_on_e",
            west = "liquid_pump_on_w",
        },
        fault = {
            north = "liquid_pump_fault_n",
            south = "liquid_pump_fault_s",
            east = "liquid_pump_fault_e",
            west = "liquid_pump_fault_w",
        },
    },
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "binary",
        one_per_tile = false,
        port_volume_l = 200,
        powered = true,
        positions = { "off", "running", "fault" },
        phases = { "liquid" },
        rate_lps = 10.0,
        max_rate_lps = 50.0,
        max_kpa = 9000.0,
        watts = 800.0,
        transfers = {
            {
                stage = 31,
                rule = "draw",
                phase = "liquid",
                from = { port = "back" },
                to = { port = "front", stop_kpa = 9000.0 },
                amount = { liters = "rate_lps" },
                bypass = "overclocked",
                leak = { share = 0.1, to = { tiles = "own" } },
                full = "blocked",
                status = "work",
            },
        },
    },
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "liquid_pump_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "You start fastening the liquid pump down.",
        done = "The liquid pump is bolted to the deck.",
    },
    transitions = {
        {
            sound = "smash",
            at = "off",
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { liquid_pump_fitting = 1 },
            start = "You start unfastening the liquid pump.",
            done = "The liquid pump comes up off the deck.",
        },
    },
}
