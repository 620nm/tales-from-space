-- tg unary_devices/airlock_pump.dm: distro L4 and waste L2 share dir (:114-120);
-- the process fills and siphons its turf and every atmos-adjacent one (:199-254).
-- Station crews also call it the 'dual-port vent' or 'equalization port'.
local native_panel = require("@lib/native_panel")
local tile_geometry = require("@lib/tile_geometry")

-- tg airlock_pump.dm:55 moves volume_rate 2000 of a 2500 L turf (0.8 per pass);
-- derive the same fraction from the pack's tile volume (3000 L -> 2400 L/s).
local TILE_LITERS = tile_geometry.width_m * tile_geometry.depth_m * tile_geometry.height_m * 1000
local PUMP_RATE_LPS = TILE_LITERS * 0.8

return {
    id = "bidirectional_vent",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    energy_network = "power",
    -- tg's AREA_USAGE_ENVIRON, atmosmachinery.dm:18 (docs/POWER.md).
    load_class = "environment",
    name_label = "lunatic/tfs:entity.bidirectional_vent.name",
    name = "bidirectional vent",
    sprite = "bidirectional_vent_off",
    script = "bidirectional_vent",
    actions = { native_panel.action({ protos = { "wrench" } }) },
    properties = {
        on = { read = { "panel", "script" }, write = { "script" }, remote = true },
        target_kpa = { read = { "panel", "script" }, write = { "script" }, remote = true },
        release_below_kpa = { read = { "panel", "script" }, write = { "script" }, remote = true },
        siphon_above_kpa = { read = { "panel", "script" }, write = { "script" }, remote = true },
        line_kpa = { read = { "panel", "script" }, remote = true },
        out_kpa = { read = { "panel", "script" }, remote = true },
        line_limit_kpa = { read = { "panel", "script" }, remote = true },
        tile_kpa = { read = { "panel", "script" }, remote = true },
        powered = { read = { "panel", "script" }, remote = true },
        controller = { read = { "panel", "script" } },
    },
    sounds = { toggle = "click" },
    link = { device_link_interface = true, role = "endpoint", auto_join = "nearest", class = "atmos" },
    occupancy = {},
    states = { "off", "blowing", "siphoning" },
    facing_sprites = {
        off = {
            south = "bidirectional_vent_off",
            north = "bidirectional_vent_off_n",
            east = "bidirectional_vent_off_e",
            west = "bidirectional_vent_off_w",
        },
        blowing = {
            south = "bidirectional_vent_blowing",
            north = "bidirectional_vent_blowing_n",
            east = "bidirectional_vent_blowing_e",
            west = "bidirectional_vent_blowing_w",
        },
        siphoning = {
            south = "bidirectional_vent_siphoning",
            north = "bidirectional_vent_siphoning_n",
            east = "bidirectional_vent_siphoning_e",
            west = "bidirectional_vent_siphoning_w",
        },
    },
    state_sprites = { blowing = "bidirectional_vent_blowing", siphoning = "bidirectional_vent_siphoning" },
    sense = {},
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "binary",
        port_layout = "stacked",
        port_channels = { "l4", "l2" },
        port_volume_l = 200,
        powered = true,
        watts = 150.0,
        on = false,
        positions = { "off", "blowing", "siphoning" },
        target_kpa = 101.325,
        release_below_kpa = 101.325,
        siphon_above_kpa = 109.431,
        -- tg airlock_pump.dm:207-254 works its turf and every atmos-adjacent one (:472-476).
        spread = "adjacent",
        rate_lps = PUMP_RATE_LPS,
        max_rate_lps = PUMP_RATE_LPS,
        transfers = {
            {
                stage = 70,
                rule = "to_pressure",
                phase = "gas",
                from = { port = "back" },
                to = { tiles = "spread" },
                target_kpa = "target_kpa",
                rate_lps = "rate_lps",
                when = { own_tile_below = "release_below_kpa" },
                status = "forward",
            },
            {
                stage = 70,
                rule = "to_pressure",
                phase = "gas",
                from = { tiles = "spread" },
                to = { port = "front_or_back" },
                target_kpa = "target_kpa",
                rate_lps = "rate_lps",
                when = { own_tile_above = "siphon_above_kpa" },
                status = "reverse",
            },
        },
    },
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "bidirectional_vent_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "lunatic/tfs:entity.bidirectional_vent.build.start",
        done = "lunatic/tfs:entity.bidirectional_vent.build.done",
    },
    transitions = {
        {
            sound = "smash",
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { bidirectional_vent_fitting = 1 },
            start = "lunatic/tfs:entity.bidirectional_vent.remove.start",
            done = "lunatic/tfs:entity.bidirectional_vent.remove.done",
        },
    },
}
