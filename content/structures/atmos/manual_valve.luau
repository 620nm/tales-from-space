-- A manual valve: a length of pipe with a wheel on it.
--
-- tg's `/obj/machinery/atmospherics/components/binary/valve`
-- (components/binary_devices/valve.dm). It is the simplest thing in
-- atmospherics and the one that teaches what the rest are: it draws no
-- power, it has no window, it has nothing to set. You turn the wheel,
-- and the two runs it sits between are either one body of gas or two.
--
-- The `atmos` block is that sentence to the engine. `fuse = "switch"`
-- means an OPEN one does not pump — it fuses (tg's
-- `custom_reconcilation`), so the two sides equalize by volume and a
-- valve is a decision about topology rather than a machine that runs.
-- Shutting it splits the gas back by what each side holds, to the mole.
--
-- One second to turn, which is tg's own (`addtimer(..., 1 SECONDS)`,
-- valve.dm:69), and it is the whole feel of the thing: an atmospherics
-- valve is a commitment, and you cannot spam the wheel out of it.
--
-- It is NOT dense. Atmospherics machinery lies in the deck at tg's
-- `GAS_PIPE_HIDDEN_LAYER` and inherits `/obj`'s density of false: you
-- walk over a valve, the way you walk over the pipe either side of it.
--
-- The two states are the two positions; the fixture script turns the wheel
-- through `sim.property.set` and voices the landed position in this pack's
-- own words ("The manual valve is open.").
return {
    id = "manual_valve",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    script = "manual_valve",
    hint_tags = { "inline_pipe" },
    actions = {
        {
            id = "turn_valve",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.turn_valve",
            held = { fact = "held.present", value = "false" },
        },
    },
    properties = {
        on = { read = { "script" }, write = { "script" } },
        switching = { read = { "script" } },
    },
    name_label = "lunatic/tfs:entity.manual_valve.name",
    name = "manual valve",
    sounds = { toggle = "valve" },
    sprite = "valve_shut_ns",
    occupancy = {},
    states = { "shut", "open" },
    -- A binary device reaches along one axis, so north and south are
    -- one picture and east and west are the other -- tg's
    -- `PIPING_CARDINAL_AUTONORMALIZE` (valve.dm:14), whose art does not
    -- even ship a south cell. Two names for two pictures.
    facing_sprites = {
        shut = {
            north = "valve_shut_ns",
            south = "valve_shut_ns",
            east = "valve_shut_ew",
            west = "valve_shut_ew",
        },
        open = {
            north = "valve_open_ns",
            south = "valve_open_ns",
            east = "valve_open_ew",
            west = "valve_open_ew",
        },
    },
    -- The wheel actually turning, which is the whole point of a valve
    -- being a commitment: you can see one being shut from down the
    -- corridor, and you can see it start before you can see it finish.
    --
    -- tg flicks these the instant the click lands
    -- (`update_icon_nopipes(TRUE)`, valve.dm:24-29, called from
    -- valve.dm:67) and then flips the position on a separate one-second
    -- timer. The art runs 1.4 seconds (five frames, `2,2,2,2,6`) and the
    -- timer runs 1.0, and THEY ARE MEANT TO DISAGREE: `flick()` is
    -- cosmetic and `addtimer(..., 1 SECONDS)` is the mechanism, so the
    -- gas is through a tenth of a second before the wheel stops moving.
    -- Reconciling the two numbers would be "improving" a tuned tg value,
    -- which is exactly what feel-parity forbids. `secs` below is the
    -- art's length; `switch_secs` is the machine's.
    moving_sprites = {
        {
            from = "shut",
            to = "open",
            secs = 1.4,
            north = "valve_opening_ns",
            south = "valve_opening_ns",
            east = "valve_opening_ew",
            west = "valve_opening_ew",
        },
        {
            from = "open",
            to = "shut",
            secs = 1.4,
            north = "valve_closing_ns",
            south = "valve_closing_ns",
            east = "valve_closing_ew",
            west = "valve_closing_ew",
        },
    },
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "binary",
        fuse = "switch",
        one_per_tile = false,
        port_volume_l = 200,
        powered = false,
        positions = { "shut", "open" },
        switch_secs = 1.0,
    },
    -- Raised from a fitting and yielding one back, which is tg's
    -- universal atmospherics construction rather than a quirk of this
    -- machine: `/obj/item/pipe/wrench_act` deletes the fitting and
    -- spawns the machine (construction.dm:268-312), and
    -- `on_deconstruction` mints the machine's `construction_type` back
    -- onto the tile (atmosmachinery.dm:511-520). Two seconds each way,
    -- tg's own (`use_tool(..., 2 SECONDS)`, atmosmachinery.dm:456).
    --
    -- No `over = "pipe"`. A binary device is not a fitting laid ON a
    -- run, it is a length OF one: tg looks for conflicting atmospherics
    -- on the turf and at nothing else (construction.dm:276-296), so a
    -- valve goes down on bare deck and the pipe is run up to it.
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "manual_valve_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "You start fastening the valve down.",
        done = "The valve is bolted to the deck.",
    },
    transitions = {
        {
            sound = "smash",
            -- No state guard, and that is tg: the valve is the one
            -- machine in the family with no `can_unwrench` override
            -- (the base var is a flat TRUE, valve.dm:11), so an open
            -- one comes up if you insist on it. What follows is the
            -- plumbing's business.
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { manual_valve_fitting = 1 },
            start = "You start unfastening the valve.",
            done = "The valve comes up off the deck.",
        },
    },
}
