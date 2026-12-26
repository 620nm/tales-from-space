local ui_label = require("@lib/ui_label")

-- Life support power unit (LSPU): a power-over-pipenet relay housed in a
-- pass-through layer manifold with an internal power cell bay.
--
-- Visually connects to pipes on all five layers along its axis just like a
-- layer adapter, but keeps each layer's pipenet isolated (`fuse = "per_layer"`).
-- Connects to any cable on layers 1, 2, or 3 (`energy_network = "power"` with
-- no `load_class`) and delivers fallback power along every attached pipenet in
-- priority order: direct wire -> UOP -> LSPU direct wire -> LSPU battery.
local STATES = {
    "unpowered",
    "powered_ready",
    "powered_active",
    "battery_ready",
    "battery_active",
    "unpowered_demand",
    "open_empty",
    "open_cell",
}

local OPEN_SELECTOR = {
    any = {
        { fact = "target.state", value = "open_empty" },
        { fact = "target.state", value = "open_cell" },
    },
}

local function axis_faces(state: string)
    return {
        north = "lspu_" .. state .. "_ns",
        south = "lspu_" .. state .. "_ns",
        east = "lspu_" .. state .. "_ew",
        west = "lspu_" .. state .. "_ew",
    }
end

return {
    id = "life_support_power_unit",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    energy_network = "power",
    category = "power",
    name_label = "lunatic/tfs:entity.life_support_power_unit.name",
    name = "life support power unit",
    sounds = { toggle = "click" },
    sprite = "lspu_unpowered_ns",
    script = "life_support_power_unit",
    occupancy = {},
    states = STATES,
    scripted_states = STATES,
    facing_sprites = {
        unpowered = axis_faces("unpowered"),
        powered_ready = axis_faces("powered_ready"),
        powered_active = axis_faces("powered_active"),
        battery_ready = axis_faces("battery_ready"),
        battery_active = axis_faces("battery_active"),
        unpowered_demand = axis_faces("unpowered_demand"),
        open_empty = axis_faces("open_empty"),
        open_cell = axis_faces("open_cell"),
    },
    appearance = {
        layers = {
            "power_cell_tier_1",
            "power_cell_tier_2",
            "power_cell_tier_3",
            "power_cell_tier_4",
            "power_cell_tier_5",
            "power_cell_led_mid",
            "power_cell_led_full",
            "lspu_led_powered_ready_ns",
            "lspu_led_powered_ready_ew",
            "lspu_led_powered_active_ns",
            "lspu_led_powered_active_ew",
            "lspu_led_battery_ready_ns",
            "lspu_led_battery_ready_ew",
            "lspu_led_battery_active_ns",
            "lspu_led_battery_active_ew",
            "lspu_led_unpowered_ns",
            "lspu_led_unpowered_ew",
            "lspu_led_unpowered_demand_ns",
            "lspu_led_unpowered_demand_ew",
        },
    },
    -- `shows` is omitted (false) so custody never exposes an installed cell
    -- while the panel is closed; the fixture script overlays it only when open.
    seats = {
        cell = {
            accepts = { tags = { "power_cell" } },
            placed = true,
            label = "lunatic/tfs:editor.life_support_power_unit.cell",
        },
    },
    -- Color-coordinated dim LED lighting driven by fixtures/life_support_power_unit.luau
    -- across all states; draws no cord load and suppresses fallback white glow.
    light = { range = 1.7, power = 0.16, color = "#E05A5A", enabled = true },
    conduit_power = {
        store_seat = "cell",
        report = true,
    },
    atmos = {
        channel = "l3",
        conduit = "pipe",
        ports = "every_layer",
        fuse = "per_layer",
        fold_cardinal = true,
        port_volume_l = 20,
        powered = false,
    },
    actions = {
        {
            id = "open_panel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.open_panel",
            held = { fact = "held.proto", value = "screwdriver" },
            target = { ["not"] = OPEN_SELECTOR },
            uses_held = true,
            suggest = true,
            suggest_implement = { item = "screwdriver" },
        },
        {
            id = "close_panel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.close_panel",
            held = { fact = "held.proto", value = "screwdriver" },
            target = OPEN_SELECTOR,
            uses_held = true,
            suggest = true,
            suggest_implement = { item = "screwdriver" },
        },
        {
            id = "insert_cell",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.insert_cell",
            held = { fact = "held.tag", value = "power_cell" },
            target = { fact = "target.state", value = "open_empty" },
            uses_held = true,
            suggest = true,
            suggest_implement = { item = "power_cell" },
        },
        {
            id = "insert_cell_occupied",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.insert_cell",
            held = { fact = "held.tag", value = "power_cell" },
            target = { fact = "target.state", value = "open_cell" },
            visible = { fact = "held.tag", value = "power_cell" },
            uses_held = true,
        },
        {
            id = "remove_cell",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.remove_cell",
            held = { fact = "held.present", value = "false" },
            target = { fact = "target.state", value = "open_cell" },
        },
    },
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "life_support_power_unit_fitting",
        tool = "wrench",
        secs = 2.0,
        start = "lunatic/tfs:entity.life_support_power_unit.build.start",
        done = "lunatic/tfs:entity.life_support_power_unit.build.done",
    },
    transitions = {
        {
            sound = "smash",
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { life_support_power_unit_fitting = 1 },
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.unfasten") },
            start = "lunatic/tfs:entity.life_support_power_unit.remove.start",
            done = "lunatic/tfs:entity.life_support_power_unit.remove.done",
        },
    },
    examine = {
        flavor = "A heavy inline electrical housing bolted across every pipe "
            .. "layer without mixing them. It taps deck cabling on any layer "
            .. "and an internal power cell to keep life support equipment "
            .. "running over the piping network.",
    },
}
