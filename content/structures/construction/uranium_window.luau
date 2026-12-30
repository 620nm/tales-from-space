-- Installed full-tile uranium-silicate window pane sitting on `glazing` above
-- `cover`. Authored as an installed `Structure` so it carries both dense
-- uranium-glass shielding and steady radioactive `emits`, while smoothing
-- seamlessly into neighboring full-tile window components.
return {
    id = "uranium_window",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.uranium_window.name",
    name = "uranium window",
    sprite = "uranium_window-0",
    occupancy = { "glass" },
    states = { "glazed", "unsealed" },
    palette_states = { "glazed" },
    smooth = {
        group = "fulltile_windows",
        flow = {
            "window_pane",
            "reinforced_window_pane",
            "lead_window_pane",
            "reinforced_lead_window_pane",
        },
        sprites = "uranium_window",
    },
    -- 40 mm heavy uranium-silicate glazing (120 kg/m2 uranium + 100 kg/m2 glass):
    -- tau_gamma = 0.007899 * 120 + 0.006250 * 100 = 1.573 -> passes ~20.7% of 1 MeV gamma.
    shielding = {
        { material = "uranium", kg_per_m2 = 120 },
        { material = "glass", kg_per_m2 = 100 },
    },
    -- 0.040 W internal gamma (~4.4 uGy/s = 15.9 mGy/h at 1 m past half-tile glass
    -- self-attenuation) + surface alpha.
    emits = {
        gamma = 0.040,
        alpha = 0.20,
    },
    examine = {
        flavor = "A full-tile pane of heavy yellow-green uranium-doped glass. "
            .. "It attenuates external gamma radiation harder than lead glass "
            .. "while glowing faintly radioactive on its own.",
    },
    transitions = {
        {
            sound = "smash",
            at = "glazed",
            tool = "screwdriver",
            secs = 4.0,
            to = "unsealed",
            start = "lunatic/tfs:entity.uranium_window.unseal.start",
            done = "lunatic/tfs:entity.uranium_window.unseal.done",
        },
        {
            sound = "smash",
            at = "unsealed",
            tool = "screwdriver",
            secs = 4.0,
            to = "glazed",
            start = "lunatic/tfs:entity.uranium_window.seal.start",
            done = "lunatic/tfs:entity.uranium_window.seal.done",
        },
        {
            sound = "smash",
            at = "unsealed",
            tool = "crowbar",
            secs = 10.0,
            yields = { uranium_sheet = 2 },
            gone = true,
            start = "lunatic/tfs:entity.uranium_window.pry.start",
            done = "lunatic/tfs:entity.uranium_window.pry.done",
        },
    },
}
