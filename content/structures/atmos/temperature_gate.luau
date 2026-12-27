-- A temperature gate: a valve that reads a thermometer.
--
-- tg's `/obj/machinery/atmospherics/components/binary/temperature_gate`
-- (components/binary_devices/temperature_gate.dm) -- "an activable gate
-- that compares the input temperature with the interface set
-- temperature to check if the gas can flow from the input side to the
-- output side or not".
--
-- Nothing else in the kit can tell one mole from another by how hot it
-- is. A pump moves whatever is in front of it; a filter sorts by which
-- gas it is. This sorts by TEMPERATURE, which is what makes it the
-- piece a freezer loop is finished with: cold gas leaves for the
-- distribution main and anything the coolers have not caught yet stays
-- in the loop for another lap.
--
-- Armed, it passes gas while its INPUT side is below `target_k` and
-- holds it back at or above. It releases towards the input's own
-- pressure rather than to a setpoint (temperature_gate.dm:76), so like
-- the pressure valve it approaches level and never crosses it -- the
-- temperature decides WHETHER, and the plumbing decides how much.
--
-- THE SENSOR CAN BE REVERSED. The flow panel or a multitool on the gate
-- inverts it (temperature_gate.dm:137-145), and the same device then
-- passes only what is HOTTER than its setting, which is the machine you
-- put on the other leg: heat leaves for the radiators, cold gas stays
-- where it is wanted. The panel shows which way round the gate reads,
-- because a reversed gate at 273 K and a broken one look identical from
-- the corridor.
--
-- It draws power (the binary base's idle draw, which
-- temperature_gate.dm does not override) and stops without it. That is
-- deliberate on tg's part and worth keeping: this is a machine with an
-- opinion, unlike the passive gate beside it, and an opinion needs the
-- lights on.
local native_panel = require("@lib/native_panel")
local pipe_alternate = require("@lib/pipe_alternate")

return {
    id = "temperature_gate",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    energy_network = "power",
    -- tg's AREA_USAGE_ENVIRON, atmosmachinery.dm:18 (docs/POWER.md).
    load_class = "environment",
    name_label = "lunatic/tfs:entity.temperature_gate.name",
    name = "temperature gate",
    sprite = "tgate_off_n",
    script = "temperature_gate",
    hint_tags = { "inline_pipe" },
    actions = {
        pipe_alternate.action("reverse_sensor", "lunatic/tfs:ui.affordance.reverse_sensor"),
        native_panel.action({ protos = { "wrench", "multitool", "rpd" } }),
    },
    properties = {
        on = { read = { "panel", "script" }, write = { "script" }, remote = true },
        target_k = { read = { "panel", "script" }, write = { "script" }, remote = true },
        inverted = { read = { "panel", "script" }, write = { "script" }, remote = true },
        in_kpa = { read = { "panel", "script" }, remote = true },
        out_kpa = { read = { "panel", "script" }, remote = true },
        in_k = { read = { "panel", "script" }, remote = true },
        out_k = { read = { "panel", "script" }, remote = true },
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
    -- "armed" rather than "open", the same word the pressure valve
    -- wears and for the same reason: the gate is watching. Whether
    -- anything is actually crossing is the gas's business.
    states = { "shut", "armed" },
    facing_sprites = {
        shut = {
            north = "tgate_off_n",
            south = "tgate_off_s",
            east = "tgate_off_e",
            west = "tgate_off_w",
        },
        armed = {
            north = "tgate_on_n",
            south = "tgate_on_s",
            east = "tgate_on_e",
            west = "tgate_on_w",
        },
    },
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "binary",
        one_per_tile = false,
        port_volume_l = 200,
        powered = true,
        watts = 100.0,
        positions = { "shut", "armed" },
        -- tg's `target_temperature = T0C` and `max_temperature = 4500`
        -- (temperature_gate.dm:10,14). The floor is TCMB and the engine
        -- holds it -- a setpoint below the coldest thing there is would
        -- be a gate that can never open.
        target_k = 273.15,
        max_k = 4500.0,
        transfers = {
            {
                stage = 34,
                rule = "relief",
                phase = "gas",
                from = { port = "back" },
                to = { port = "front" },
                temperature_below = "target_k",
                invert = "inverted",
            },
        },
    },
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "temperature_gate_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "You start fastening the temperature gate down.",
        done = "The temperature gate is bolted to the deck.",
    },
    transitions = {
        {
            sound = "smash",
            -- tg's `can_unwrench`: "You cannot unwrench [src], turn it
            -- off first!" (temperature_gate.dm:131-135).
            at = "shut",
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { temperature_gate_fitting = 1 },
            start = "You start unfastening the temperature gate.",
            done = "The temperature gate comes up off the deck.",
        },
    },
}
