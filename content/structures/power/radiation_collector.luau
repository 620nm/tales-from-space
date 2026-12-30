-- Radiation collector array: harvests incident ionizing radiation into grid
-- power when switched active with a plasma-charged vessel or gas tank docked.
--
-- Physical conversion (`content/lib/radiation/power.luau`):
--   * Collector cross-section `area_m2 = 1.0` (`receives_radiation`), tracking
--     per-pass `absorbed_j` and cumulative dose (`tracks_total = true`).
--   * Converts at 25% efficiency (`output_w <= absorbed_w` strictly), bounded by
--     both `absorbed_j / radiation_seconds` and live incident `flux_w_m2 * 1 m2`.
--   * Requires a docked vessel/gas tank holding gaseous `plasma` (`> 1e-6 mol`),
--     whose plasma undergoes gamma radiolysis into `tritium`
--     (`content/reactions/plasma_radiolysis.luau`).
--   * Primary click with a held `gas_tank` or `vessel` docks it; primary click
--     with an empty hand toggles `off` / `active`; `alt_primary` ejects the
--     docked vessel.
local ui_label = require("@lib/ui_label")

local EMPTY_HAND = { fact = "held.present", value = "false" }
local DOCKABLE_HELD = {
    any = {
        { fact = "held.tag", value = "gas_tank" },
        { fact = "held.tag", value = "vessel" },
    },
}
local NEEDS_VESSEL = ui_label.pack("lunatic/tfs:entity.radiation_collector.needs_vessel")

return {
    id = "radiation_collector",
    category = "power",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    output_w = 0,
    properties = {
        output_w = { read = { "script" }, write = { "script" } },
    },
    name_label = "lunatic/tfs:entity.radiation_collector.name",
    name = "radiation collector",
    sprite = "radiation_collector_off",
    occupancy = { "machine" },
    script = "radiation_collector",
    states = { "off", "active" },
    state_sprites = {
        off = "radiation_collector_off",
        active = "radiation_collector_active",
    },
    receives_radiation = {
        area_m2 = 1.0,
        tracks_total = true,
    },
    seats = {
        dock = {
            shows = true,
            accepts = { tags = { "vessel", "gas_tank" } },
        },
    },
    dock = { seat = "dock" },
    gestures = { "alt_primary" },
    interaction_labels = {
        alt_primary = { label = "lunatic/tfs:ui.affordance.eject_vessel" },
    },
    actions = {
        {
            id = "dock",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.insert_vessel",
            held = DOCKABLE_HELD,
            uses_held = true,
            needs = NEEDS_VESSEL,
        },
        {
            id = "toggle_collector",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.turn_on",
            visible = { fact = "target.state", value = "off" },
            held = EMPTY_HAND,
        },
        {
            id = "toggle_collector",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.turn_off",
            visible = { fact = "target.state", value = "active" },
            held = EMPTY_HAND,
        },
    },
    examine = {
        flavor = "A heavy radiation collector array with an insulated cradle "
            .. "for a plasma tank or pressure vessel. Harvests incident "
            .. "ionizing radiation into electrical power while active.",
    },
}
