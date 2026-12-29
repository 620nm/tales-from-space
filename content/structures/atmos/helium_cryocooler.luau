-- The helium cryocooler: a specialist closed-cycle liquefier that pulls a
-- connected pipe run all the way down to the 2.7 K cosmic background floor,
-- below helium's 4.22 K normal boiling point.
--
-- Unlike the general-purpose `thermomachine` (73.15 K stock floor, 3.5 kW,
-- 5,000 J/K bath), this unit is tuned for liquid helium recovery and cooling:
-- it reaches 2.7 K out of the crate (`min_k = 2.7`, `target_k = 2.7`,
-- `max_k = 293.15`), works slowly (`heat_j_per_k = 2500.0`), and draws
-- heavy power (`watts = 18000.0`) on the environment channel so a blackout
-- stops cryogenic recovery immediately.
--
-- Native `atmos.positions` carries two working slots (`idle`, `running`)
-- because `PipeDevice::position()` maps both switched-off and unfed states
-- to slot 0 (`working() == false`); `unpowered` is declared in `states` and
-- `state_sprites` for visual parity with the art sheet (`helium_cryocooler_*`).
local native_panel = require("@lib/native_panel")

return {
    id = "helium_cryocooler",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    load_class = "environment",
    name_label = "lunatic/tfs:entity.helium_cryocooler.name",
    name = "helium cryocooler",
    sprite = "helium_cryocooler_idle",
    script = "helium_cryocooler",
    actions = { native_panel.action() },
    properties = {
        on = { read = { "panel", "script" }, write = { "script" }, remote = true },
        target_k = { read = { "panel", "script" }, write = { "script" }, remote = true },
        in_k = { read = { "panel", "script" }, remote = true },
        in_kpa = { read = { "panel", "script" }, remote = true },
        powered = { read = { "panel", "script" }, remote = true },
        controller = { read = { "panel", "script" } },
    },
    sounds = { toggle = "click" },
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "nearest",
        class = "atmos",
    },
    occupancy = { "machine" },
    examine = {
        flavor = "A closed-cycle pulse-tube helium liquefier built to chill a pipe run down to liquid helium temperatures.",
    },
    states = { "idle", "running", "unpowered" },
    state_sprites = {
        idle = "helium_cryocooler_idle",
        running = "helium_cryocooler_running",
        unpowered = "helium_cryocooler_unpowered",
    },
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "unary",
        port_volume_l = 200,
        powered = true,
        watts = 18000.0,
        fixed_body = true,
        positions = { "idle", "running" },
        target_k = 2.7,
        min_k = 2.7,
        max_k = 293.15,
        heat_j_per_k = 2500.0,
        transfers = {
            {
                stage = 42,
                rule = "bath",
                port = "back",
                target_k = "target_k",
                heat_j_per_k = "heat_j_per_k",
                floor_k = 2.7,
            },
        },
    },
}
