-- A volumetric pump: the machine you move a TANKFUL with.
--
-- tg's `/obj/machinery/atmospherics/components/binary/volume_pump`
-- (components/binary_devices/volume_pump.dm), whose whole description
-- is "a pump that moves gas by volume". The pump beside it works to
-- a pressure and stops when it gets there; this one has no notion of
-- arriving. It moves `rate_lps` liters a second and keeps moving them,
-- which is what you want when the job is "empty that canister into this
-- line" and not "hold this line at an atmosphere".
--
-- `rate_lps` is tg's `transfer_rate`, out of the box at its
-- `MAX_TRANSFER_RATE` of 200 L/s (volume_pump.dm:23) -- which is the
-- whole 200 L of the input port every pass, so a fresh one is wide
-- open. `max_kpa` is its `VOLUME_PUMP_MAX_OUTPUT_PRESSURE`: not a
-- setpoint (this machine has none) but the pressure the mechanism is
-- rated to push against, and the mark the panel's gauge is drawn
-- against.
--
-- THE LIMITERS. Above that rated pressure it simply stops -- unless
-- somebody takes a MULTITOOL to it, which disables the limits and makes
-- the machine leak a tenth of everything it moves into the room it is
-- standing in (volume_pump.dm:97-101,162-170). That is the trade, and
-- it is a deliberate one: a line pressurized past what the kit is rated
-- for, paid for in the air an engineer is breathing. Somewhere with no
-- room to leak into it jams and turns its own limiters back on.
--
-- It is NOT dense: atmospherics machinery lies in the deck and you walk
-- over it, like the pipe either side.
local native_panel = require("@lib/native_panel")
local pipe_alternate = require("@lib/pipe_alternate")

return {
    id = "volume_pump",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    energy_network = "power",
    -- tg's AREA_USAGE_ENVIRON, atmosmachinery.dm:18 (docs/POWER.md).
    load_class = "environment",
    name_label = "lunatic/tfs:entity.volume_pump.name",
    name = "volumetric pump",
    sprite = "volpump_off_n",
    script = "volume_pump",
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
    -- A binary device reaches along one AXIS, so north and south share a
    -- picture and east and west share the other -- tg's
    -- `PIPING_CARDINAL_AUTONORMALIZE`, whose art does not even ship a
    -- south cell.
    facing_sprites = {
        off = {
            north = "volpump_off_n",
            south = "volpump_off_s",
            east = "volpump_off_e",
            west = "volpump_off_w",
        },
        running = {
            north = "volpump_on_n",
            south = "volpump_on_s",
            east = "volpump_on_e",
            west = "volpump_on_w",
        },
    },
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "binary",
        one_per_tile = false,
        port_volume_l = 200,
        powered = true,
        positions = { "off", "running" },
        rate_lps = 200.0,
        max_rate_lps = 200.0,
        max_kpa = 9000.0,
        watts = 4500.0,
        transfers = {
            {
                stage = 31,
                rule = "draw",
                phase = "gas",
                from = { port = "back", min_from_pa = 10.0 },
                to = { port = "front", stop_kpa = 9000.0 },
                amount = { port_share = "rate_lps" },
                bypass = "overclocked",
                leak = { share = 0.1, to = { tiles = "own" } },
            },
        },
    },
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "volume_pump_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "You start fastening the volumetric pump down.",
        done = "The volumetric pump is bolted to the deck.",
    },
    transitions = {
        {
            sound = "smash",
            -- Only while it is OFF. tg's `can_unwrench`: "You cannot
            -- unwrench [src], turn it off first!" (volume_pump.dm:156-160)
            -- -- said here by the state guard, which answers a wrench
            -- swung at a running one with "The volumetric pump must
            -- be off first."
            at = "off",
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { volume_pump_fitting = 1 },
            start = "You start unfastening the volumetric pump.",
            done = "The volumetric pump comes up off the deck.",
        },
    },
}
