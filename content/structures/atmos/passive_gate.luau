-- A passive gate: the machine that keeps a department breathing
-- through a blackout.
--
-- tg's `/obj/machinery/atmospherics/components/binary/passive_gate`
-- (components/binary_devices/passive_gate.dm), and its own file
-- describes it better than a paraphrase can: "similar to the regular
-- pump except: it doesn't require power, can not transfer low pressure
-- to higher pressure (so it's more like a valve where you can control
-- the flow), passes gas when output pressure lower than target
-- pressure".
--
-- So it is a one-way tap. Open it and gas runs DOWNHILL from the back
-- port to the front until the front reaches `target_kpa` or the two
-- sides come level, whichever happens first; it will never push, and no
-- setting makes it. Put one between the mains and a department and that
-- department keeps its air at whatever the mains can give it by
-- themselves -- which is the point, because that is the moment the
-- pumps have stopped.
--
-- `powered` is false by default for this mechanism (tg's
-- `use_power = NO_POWER_USE`, passive_gate.dm:19) and this file does not
-- override it: a gate that needed power would be a pump with extra
-- steps.
local native_panel = require("@lib/native_panel")

return {
    id = "passive_gate",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    name_label = "lunatic/tfs:entity.passive_gate.name",
    name = "passive gate",
    sprite = "passgate_off_n",
    script = "passive_gate",
    hint_tags = { "inline_pipe" },
    actions = { native_panel.action({ protos = { "wrench", "rpd" } }) },
    properties = {
        on = { read = { "panel", "script" }, write = { "script" }, remote = true },
        target_kpa = { read = { "panel", "script" }, write = { "script" }, remote = true },
        in_kpa = { read = { "panel", "script" }, remote = true },
        out_kpa = { read = { "panel", "script" }, remote = true },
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
    states = { "shut", "open" },
    facing_sprites = {
        shut = {
            north = "passgate_off_n",
            south = "passgate_off_s",
            east = "passgate_off_e",
            west = "passgate_off_w",
        },
        open = {
            north = "passgate_on_n",
            south = "passgate_on_s",
            east = "passgate_on_e",
            west = "passgate_on_w",
        },
    },
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "binary",
        one_per_tile = false,
        port_volume_l = 200,
        powered = false,
        positions = { "shut", "open" },
        -- tg's `target_pressure = ONE_ATMOSPHERE` and its dial's
        -- `MAX_OUTPUT_PRESSURE` (passive_gate.dm:21,45).
        target_kpa = 101.325,
        max_kpa = 4500.0,
        transfers = {
            {
                stage = 32,
                rule = "relief",
                phase = "gas",
                from = { port = "back" },
                to = { port = "front" },
                target_kpa = "target_kpa",
            },
        },
    },
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "passive_gate_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "You start fastening the passive gate down.",
        done = "The passive gate is bolted to the deck.",
    },
    transitions = {
        {
            sound = "smash",
            -- tg's `can_unwrench` again, and note that this one has no
            -- `is_operational` in it (passive_gate.dm:108-112): an
            -- unpowered machine is open or shut on its own account, so
            -- open is open and you do not pull it out of a live line.
            at = "shut",
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { passive_gate_fitting = 1 },
            start = "You start unfastening the passive gate.",
            done = "The passive gate comes up off the deck.",
        },
    },
}
