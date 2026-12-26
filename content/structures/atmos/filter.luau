-- A filter: the fork in the pipe that every waste loop is built
-- out of.
--
-- tg's `/obj/machinery/atmospherics/components/trinary/filter`
-- (components/trinary_devices/filter.dm). It is the first machine here
-- with THREE mouths: gas comes in at the back, whatever the roster
-- names leaves by the side port, and everything else carries straight
-- on out the front. Chain one per gas and a mixed atmosphere comes
-- apart into bottles, which is the whole of tg's atmospherics
-- department.
--
-- `ports = "trinary"` plus a `sort` transfer row is that sentence to the
-- engine: a trinary's mouths are behind the facing, the facing, and
-- `turn(dir, -90)` (trinary_devices.dm:43-51). Point one into a straight
-- run and the side port stares at bare deck, and a filter with a mouth on
-- nothing does not run at all -- tg refuses the same way (`nodes[1] &&
-- nodes[2] && nodes[3]`, filter.dm:58). It wants a T.
--
-- `rate_lps` is tg's `MAX_TRANSFER_RATE`, and it is a rate over the
-- input mouth's own 200 L rather than an absolute flow: at 200 L/s the
-- machine passes exactly a portful each pass, and turning it down to
-- 100 halves that. An empty `filter` list is tg's own default and means
-- everything goes straight through -- a filter with nothing selected is
-- a length of pipe with a rate limit, not a wall.
--
-- Off out of the box, as tg's is. The window is where it gets switched
-- on: unlike the manual valve there is no wheel here, and an empty hand
-- on one opens its panel (tg's `ui_interact`, filter.dm:123-127).
--
-- It is NOT dense, and it hides in the deck with the rest of the
-- plumbing.
--
-- No power hookup yet, the same gap the pump has: tg's filter draws
-- idle power and stops when the area does. It lands with the rest of
-- the kit.
local native_panel = require("@lib/native_panel")

local flipped_facing_sprites = {
    off = {
        north = "filter_f_off_n",
        south = "filter_f_off_s",
        east = "filter_f_off_e",
        west = "filter_f_off_w",
    },
    running = {
        north = "filter_f_on_n",
        south = "filter_f_on_s",
        east = "filter_f_on_e",
        west = "filter_f_on_w",
    },
}

local flipped_transitions = {
    {
        sound = "smash",
        at = "off",
        tool = "wrench",
        secs = 2.0,
        gone = true,
        yields = { filter_flipped_fitting = 1 },
        start = "You start unbolting the filter.",
        done = "The filter comes up off the pipe.",
    },
}

return {
    id = "filter",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    energy_network = "power",
    -- tg's AREA_USAGE_ENVIRON, atmosmachinery.dm:18 (docs/POWER.md).
    load_class = "environment",
    name_label = "lunatic/tfs:entity.filter.name",
    name = "filter",
    sprite = "filter_off_n",
    script = "filter",
    actions = { native_panel.action({ protos = { "wrench" } }) },
    properties = {
        on = { read = { "panel", "script" }, write = { "script" }, remote = true },
        filter = { read = { "panel", "script" }, write = { "script" }, remote = true },
        rate_lps = { read = { "panel", "script" }, write = { "script" }, remote = true },
        in_kpa = { read = { "panel", "script" }, remote = true },
        side_kpa = { read = { "panel", "script" }, remote = true },
        out_kpa = { read = { "panel", "script" }, remote = true },
        line_limit_kpa = { read = { "panel", "script" }, remote = true },
        powered = { read = { "panel", "script" }, remote = true },
        controller = { read = { "panel", "script" } },
    },
    sounds = { toggle = "click" },
    -- ON THE ROOM'S NETWORK. An endpoint carries its own address and
    -- joins one hub, which is how an air alarm comes to draw this
    -- machine's settings instead of a crewman kneeling at it. The class
    -- word is what stops the alarm adopting the comms box next to it
    -- (docs/content-schema/link.md).
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "nearest",
        class = "atmos",
    },
    occupancy = {},
    states = { "off", "running" },
    -- Four pictures per position, where a binary device has two: a
    -- trinary reaches three ways, so every rotation is a different
    -- machine to look at.
    facing_sprites = {
        off = {
            north = "filter_off_n",
            south = "filter_off_s",
            east = "filter_off_e",
            west = "filter_off_w",
        },
        running = {
            north = "filter_on_n",
            south = "filter_on_s",
            east = "filter_on_e",
            west = "filter_on_w",
        },
    },
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "trinary",
        port_volume_l = 200,
        powered = true,
        mouth_cap = "inline",
        positions = { "off", "running" },
        rate_lps = 200.0,
        max_rate_lps = 200.0,
        watts = 600.0,
        transfers = {
            {
                stage = 35,
                rule = "split",
                phase = "gas",
                from = { port = "back" },
                matched_to = { port = "side", stop_kpa = 4500.0 },
                rest_to = { port = "front", stop_kpa = 4500.0 },
                rate_lps = "rate_lps",
                status = "work",
            },
        },
    },
    -- The round trip, exactly as the connector port's is: a fitting
    -- goes down and a wrench stands the machine up as the center
    -- section between the neighboring runs
    -- (docs/CONSTRUCTION.md, "Fittings, portables, and the round trip").
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "filter_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "You start bolting the filter down.",
        done = "The filter is seated on the pipe.",
    },
    transitions = {
        {
            sound = "smash",
            -- Only while it is OFF. tg's `can_unwrench` refuses a
            -- running filter outright ("turn off!", filter.dm:176-180),
            -- and here that is not a special case in the engine: the
            -- row simply belongs to the "off" state, so a running one
            -- has no wrench row and is told "The filter must be off
            -- first."
            at = "off",
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { filter_fitting = 1 },
            start = "You start unbolting the filter.",
            done = "The filter comes up off the pipe.",
        },
    },
    -- The preconfigurations. tg ships eighteen `/filter/atmos/<gas>`
    -- subtypes, each the base machine with `on = TRUE` and one gas in
    -- `filter_type` (filter.dm:224-229), because a waste loop is a
    -- CHAIN of filters and a mapper laying one should not have to open
    -- eighteen panels. Here each is a line: `props` is the placement
    -- bag any map could already write by hand, said once
    -- (docs/MAP-PROPERTIES.md, docs/CONTENT-SCHEMA.md §1.1a).
    --
    -- None of them declares a `build`: a preset is something a MAP
    -- lays, not something a player raises, and tg agrees — every preset
    -- filter shares the base's `construction_type`, so the fitting in
    -- your hands only ever knows how to become a plain filter.
    variants = {
        co2 = {
            name_label = "lunatic/tfs:entity.filter.co2.name",
            name = "carbon dioxide filter",
            sprite = "filter_on_n",
            props = { on = true, filter = "co2" },
        },
        n2 = {
            name_label = "lunatic/tfs:entity.filter.n2.name",
            name = "nitrogen filter",
            sprite = "filter_on_n",
            props = { on = true, filter = "n2" },
        },
        co2_flipped = {
            name_label = "lunatic/tfs:entity.filter.co2_flipped.name",
            name = "mirrored carbon dioxide filter",
            sprite = "filter_f_on_n",
            props = { on = true, filter = "co2", flipped = true },
            facing_sprites = flipped_facing_sprites,
            transitions = flipped_transitions,
        },
        n2_flipped = {
            name_label = "lunatic/tfs:entity.filter.n2_flipped.name",
            name = "mirrored nitrogen filter",
            sprite = "filter_f_on_n",
            props = { on = true, filter = "n2", flipped = true },
            facing_sprites = flipped_facing_sprites,
            transitions = flipped_transitions,
        },
        -- The mirrored machine, which is NOT a turned one: tg's
        -- `get_node_connects` swaps node1 and node3 and leaves node2
        -- where it is (trinary_devices.dm:43-51), so the flow reverses
        -- along the axis while the side port keeps its wall — the
        -- filtered outlet ends up on the other hand of the stream. A
        -- pipe run bending the other way needs it.
        --
        -- It is the one variant with a `build` of its own, because it
        -- is the one a player raises: its own fitting goes down and the
        -- same fitting comes back up, which is why its `transitions`
        -- are restated too.
        flipped = {
            name_label = "lunatic/tfs:entity.filter.flipped.name",
            name = "mirrored filter",
            sprite = "filter_f_off_n",
            props = { flipped = true },
            facing_sprites = flipped_facing_sprites,
            build = {
                sound = "smash",
                on = { "component:station_base", "component:catwalk" },
                from_item = "filter_flipped_fitting",
                tool = "wrench",
                secs = 2.0,
                start = "You start bolting the filter down.",
                done = "The filter is seated on the pipe.",
            },
            transitions = flipped_transitions,
        },
    },
}
