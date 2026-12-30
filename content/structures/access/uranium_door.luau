-- Heavy uranium-lined powered sliding airlock: shares `airlock` swing timing,
-- latches, and behavior (`content/fixtures/airlock.luau`). When closed, its
-- 2.5 cm solid uranium leaf (474 kg/m2) cuts 1 MeV gamma to ~2.0% while
-- emitting steady background gamma and alpha; opening drops shielding to zero
-- natively (`1 - open_fraction`).
local ordinary_use = { ["not"] = { fact = "held.proto", value = "doorjack" } }

return {
    id = "uranium_door",
    entity_class = "passage",
    visual_layer = "fixture",
    energy_network = "power",
    load_class = "environment",
    name_label = "lunatic/tfs:entity.uranium_door.name",
    name = "uranium door",
    sprite = "uranium_door",
    fixture = "Door",
    fixture_glyph = false,
    -- 2.5 cm solid uranium leaf (18950 kg/m3 * 0.025 m = 473.75 kg/m2) + steel frame (30 kg/m2):
    -- tau_gamma = 0.007899 * 474 + 0.005995 * 30 = 3.924 -> passes ~1.98% of 1 MeV gamma when closed.
    shielding = {
        { material = "uranium", kg_per_m2 = 474 },
        { material = "steel", kg_per_m2 = 30 },
    },
    -- 0.15 W internal gamma (~5.1 uGy/s = 18.4 mGy/h at 1 m past closed leaf's own
    -- half-tile attenuation) + surface alpha.
    emits = {
        gamma = 0.15,
        alpha = 0.40,
    },
    occupancy = { "door" },
    states = { "idle" },
    state_occupancy = { idle = { "door" } },
    door_profile = {
        opening = {
            seconds = 0.6,
            movement_at = 0.5,
            air_at = 0.5,
            projectile_at = 0.5,
            opacity_at = 0.1,
            sound = "airlock_open",
        },
        closing = {
            seconds = 0.6,
            movement_at = 0.2,
            air_at = 0.2,
            projectile_at = 0.2,
            opacity_at = 0.5,
            sound = "airlock_close",
        },
        autoclose = { after_seconds = 3 },
        open_visual_layer = "fixture",
        closed_visual_layer = "closed_door",
    },
    latches = {
        { id = "bolted", holds = true, needs_power = true, needs_stillness = true },
        { id = "emergency", waives_access = true, waives_cycle_link = true },
    },
    script = "airlock",
    actions = {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            held = ordinary_use,
            label = "lunatic/tfs:action.open",
            target = {
                all = {
                    { fact = "target.door_open", value = "false" },
                    {
                        any = {
                            { fact = "target.door_powered", value = "true" },
                            { fact = "held.present", value = "false" },
                        },
                    },
                },
            },
        },
        {
            id = "close",
            gesture = "primary",
            route = "receiver",
            held = ordinary_use,
            label = "lunatic/tfs:action.close",
            target = {
                all = {
                    { fact = "target.door_open", value = "true" },
                    { fact = "target.door_powered", value = "true" },
                },
            },
        },
    },
    link = { device_link_interface = true, role = "endpoint", class = "atmos" },
    category = "power",
    paints = {
        {
            id = "uranium",
            closed = "uranium_door",
            open = "uranium_door_open",
            opening = "uranium_door_opening",
            closing = "uranium_door_closing",
        },
    },
    examine = {
        flavor = "A powered sliding airlock leaf forged from 2.5 cm of solid "
            .. "uranium (474 kg/m2 U, 30 kg/m2 steel). It heavily shields hard "
            .. "gamma rays when closed while emitting steady radiation of its own.",
    },
}
