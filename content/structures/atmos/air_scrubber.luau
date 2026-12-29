-- An air scrubber: the half of the air loop that runs backwards.
--
-- tg's `/obj/machinery/atmospherics/components/unary/vent_scrubber`
-- (components/unary_devices/vent_scrubber.dm) -- "has a valve and pump
-- attached to it", which is tg being modest about the machine that
-- makes a sealed station habitable.
--
-- Everything else in the kit moves gas between two pipes. This moves it
-- between a ROOM and a pipe, the unpopular way: out of the corridor the
-- crew is standing in and into a waste main. A vent supplies; this
-- takes away; between them a station's atmosphere is a loop instead of
-- a bottle slowly emptying.
--
-- ONE POSTURE, TWO DIALS. The gases the roster NAMES come out to the
-- last mole, always -- carbon dioxide out of the crate, which is what
-- the crew exhale. The WHOLE-AIR setting is the bulk draw, and the
-- floor is where it stops: whole air over a floor is the return
-- grille, whole air with the floor at zero is the siphon, emptied to
-- vacuum. There is no separate direction switch any more -- tg needed
-- one because its scrubber could not otherwise spell "take
-- everything", and these two dials already do. The emergency still
-- reads from the corridor, but as a JUDGMENT: the purge picture goes
-- up when a pass sees whole air leaving a room below the safe line,
-- never on a switch's word.
--
-- THE FLOOR, WHICH IS NOT tg's. The named gases come out regardless;
-- whole air comes back as well while the room is over `target_kpa`,
-- stopping there. tg has no such dial, and
-- does not need one -- a tg hull does not lose heat, so its air loop
-- only ever carries gases away. This one RADIATES, and a room left
-- alone goes from shirtsleeves to freezing in about fifty minutes, so
-- the loop that keeps a station habitable is a HEATING loop and this
-- machine is its return grille. The floor is what makes the failure
-- mode of a return grille "the room got cold" rather than "the room got
-- emptied".
--
-- What this file ships is what a placed one is: carbon dioxide always,
-- five liters a second, and whole air back down to a floor just under
-- the vent's release line (docs/ATMOS.md §8). Zero on the floor is tg
-- exactly -- a machine that only ever carries its named gases away.
--
-- WHAT STOPS IT. Fifty atmospheres in its own waste line and the fan
-- gives up (tg's `ATMOS_PUMP_MAX_PRESSURE`). A scrubber is not a
-- compressor: if nothing is emptying the waste main at the other end,
-- the main fills and every scrubber on it quietly stops. That is the
-- fault an atmospherics technician is supposed to find, and the panel
-- says "FULL" rather than leaving them to guess.
--
-- Powered, and firmly (tg's `use_power = IDLE_POWER_USE`): a scrubber
-- that kept working through a blackout would make the one crisis this
-- whole kit exists for survivable by accident.
return {
    id = "air_scrubber",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    energy_network = "power",
    -- tg's AREA_USAGE_ENVIRON, atmosmachinery.dm:18 (docs/POWER.md).
    load_class = "environment",
    -- The one thing this machine says that is not mechanism: it
    -- repeats onto the network what the engine just decided about the
    -- air on its own tile (fixtures/air_scrubber.luau).
    script = "air_scrubber",
    name_label = "lunatic/tfs:entity.air_scrubber.name",
    name = "air scrubber",
    sprite = "scrubber_off_n",
    -- The click lib/scrubber_panel.luau answers: an empty hand or anything
    -- but the wrench opens the window (the hint the native panel verb gave).
    actions = {
        {
            id = "view_interface",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
            visible = { ["not"] = { fact = "held.proto", value = "wrench" } },
        },
    },
    properties = {
        on = { read = { "panel", "script" }, write = { "script" }, remote = true },
        whole_air = { read = { "panel", "script" }, write = { "script" }, remote = true },
        filter = { read = { "panel", "script" }, write = { "script" }, remote = true },
        service = { read = { "panel", "script" }, write = { "script" }, remote = true },
        rate_lps = { read = { "panel", "script" }, write = { "script" }, remote = true },
        floor_kpa = { read = { "panel", "script" }, write = { "script" }, remote = true },
        line_kpa = { read = { "panel", "script" }, remote = true },
        line_limit_kpa = { read = { "panel", "script" }, remote = true },
        tile_kpa = { read = { "panel", "script" }, remote = true },
        powered = { read = { "panel", "script" }, remote = true },
        blocked = { read = { "panel", "script" }, remote = true },
        controller = { read = { "panel", "script" } },
    },
    sounds = { adjust = "click", toggle = "click" },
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
    -- THREE positions, which is one more than most machines have. The
    -- third picture is the JUDGED emergency: a pass that sees whole
    -- air leaving a room below the safe line paints it, so someone
    -- walking past a room actually being emptied can tell at a
    -- glance. A map may still stand one down in "siphoning" -- that
    -- state is shorthand for whole air with no floor.
    states = { "off", "scrubbing", "siphoning" },
    facing_sprites = {
        off = {
            north = "scrubber_off_n",
            south = "scrubber_off_s",
            east = "scrubber_off_e",
            west = "scrubber_off_w",
        },
        scrubbing = {
            north = "scrubber_on_n",
            south = "scrubber_on_s",
            east = "scrubber_on_e",
            west = "scrubber_on_w",
        },
        siphoning = {
            north = "scrubber_purge_n",
            south = "scrubber_purge_s",
            east = "scrubber_purge_e",
            west = "scrubber_purge_w",
        },
    },
    sense = {},
    atmos = {
        conduit = "pipe",
        ports = "unary",
        port_volume_l = 200,
        powered = true,
        mouth_cap = "scrub",
        -- LAYER 2, which is where tg puts scrubbers and very nearly
        -- only where: counted across every map file it ships,
        -- `vent_scrubber/on/layer2` appears 1860 times and every other
        -- layer once. Supply is layer 4 by the same count, and the two
        -- conventions together are what let a supply main and a waste
        -- main share a corridor without becoming one body of gas. A
        -- scrubber on the default layer would join the distro it is
        -- supposed to be the return half of.
        channel = "l2",
        -- On out of the crate, matching `vent.luau` and tg's mapped
        -- `vent_scrubber/on/layer2`.
        on = true,
        -- Off, running, and the judged emergency. The third slot is
        -- what tg's `scrub_purge` is for -- and naming it on a
        -- placement means "whole air, no floor" from the first tick.
        positions = { "off", "scrubbing", "siphoning" },
        -- Five liters a second out of the crate, against tg's
        -- `volume_rate = 200` (vent_scrubber.dm:26), which is the dial's
        -- CEILING here. A grille at 200 empties a small room's excess in
        -- one pass and outruns the main that feeds it; at five it keeps
        -- pace with a supply vent and a whole department's grilles do
        -- not drain one distribution main between them. The panel goes
        -- to 200 for a technician who wants tg's machine.
        rate_lps = 5.0,
        max_rate_lps = 200.0,
        watts = 400.0,
        -- tg's `filter_types = list(/datum/gas/carbon_dioxide)`
        -- (vent_scrubber.dm:24): what the crew breathe out, and the
        -- only thing a scrubber needs to be set to on an ordinary day.
        filter = { "co2" },
        -- The FLOOR, in kPa. The gases named above come out to the
        -- last mole regardless; the floor is where the machine stops
        -- taking WHOLE air back as well. 100 kPa: just under the supply
        -- vent's release line of one atmosphere, so the room sits in
        -- the band between them and the loop circulates -- see the
        -- note at the top. Zero is tg's scrubber, which never returns
        -- whole air at all.
        target_kpa = 100.0,
        -- The SERVICE FACTOR ships at 1 -- one grille, its own tile,
        -- tg's machine. The panel offers 5 (its own tile plus the
        -- four cardinals) and 9 (the whole 3x3 ring, tg's widenet),
        -- `service` multiplies the ceiling across serviced tiles.
        service = 1,
        -- THE WORK, as two draw rows out of the serviced tiles into the
        -- waste main behind it (the engine's docs/atmos/in-line-machines.md).
        -- Both stop at fifty atmospheres in the main, tg's
        -- `ATMOS_PUMP_MAX_PRESSURE` (atmos_machinery.dm:26), and take
        -- `rate_lps` liters' share of each tile a pass.
        transfers = {
            -- The named gases, each by its share of what the roster names
            -- (vent_scrubber.dm:221-272, quadratic weighting), a trace
            -- under 0.01 mol taken whole (`MINIMUM_MOLES_TO_SCRUB`,
            -- vent_scrubber.dm:219). A take of 9.62e-5 of the tile's
            -- standard moles a second holds its room live: 0.002 mol per
            -- 0.5 s pass on a 1 m3 cell, 0.006 on this pack's 3 m3 cell
            -- (`simulation.tile`, content/capabilities.luau).
            {
                stage = 20,
                rule = "draw",
                phase = "gas",
                from = { tiles = "service" },
                to = { port = "back", stop_kpa = 5066.25 },
                amount = { cell_share = "rate_lps" },
                substances = { roster = true, weight = "share", floor_mol = 0.01 },
                keep_live_per_s = 9.62e-5,
                full = "idle",
                status = "work",
            },
            -- Whole air back down to the floor, while whole air is on or a
            -- floor is set. Moving any with its own tile under 85 kPa, the
            -- pressure this station calls SAFE to stand in, is the judged
            -- emergency, the third picture: a scrubber turned round in a
            -- full room looks ordinary, and a corridor going red is one
            -- actually emptying. Raise it and the station cries wolf.
            {
                stage = 20,
                rule = "draw",
                phase = "gas",
                from = { tiles = "service", floor_kpa = "target_kpa" },
                to = { port = "back", stop_kpa = 5066.25 },
                amount = { cell_share = "rate_lps" },
                enabled_by = { "roster_all", "target_kpa" },
                reversed_below_kpa = 85.0,
                full = "idle",
                status = "work",
            },
        },
    },
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "air_scrubber_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "You start fastening the air scrubber down.",
        done = "The air scrubber is bolted to the deck, grille upward.",
    },
    transitions = {
        {
            sound = "smash",
            -- Only while it is off. tg's scrubber inherits the family
            -- `can_unwrench`, and a running one is drawing a room's air
            -- into a charged main -- not something to interrupt with a
            -- wrench.
            at = "off",
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { air_scrubber_fitting = 1 },
            start = "You start unfastening the air scrubber.",
            done = "The air scrubber comes up off the deck.",
        },
    },
    variants = {
        layer3 = { name_label = "lunatic/tfs:entity.air_scrubber_layer3.name", name = "air scrubber (layer 3)", props = { channel = "l3" } },
    },
}
