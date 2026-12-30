-- Installed uranium deck plate: 1.5 cm solid uranium (284 kg/m2) laid over the
-- deck cover layer. Authored as an installed `Structure` so it carries both
-- vertical `floor_shielding` (~89% 1 MeV gamma cut across levels) and steady
-- prototype `emits`.
return {
    id = "uranium_floor",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.uranium_floor.name",
    name = "uranium floor",
    sprite = "uranium_floor",
    occupancy = {},
    -- 1.5 cm solid uranium plate (18950 kg/m3 * 0.015 m = 284.25 kg/m2):
    -- tau_gamma = 0.007899 * 284 = 2.243 -> passes ~10.6% of vertical 1 MeV gamma.
    floor_shielding = { { material = "uranium", kg_per_m2 = 284 } },
    -- Single-sheet-equivalent deck emission (0.015 W gamma + surface alpha).
    emits = {
        gamma = 0.015,
        alpha = 0.25,
    },
    transitions = {
        {
            sound = "crowbar",
            tool = "crowbar",
            gone = true,
            yields = { uranium_sheet = 1 },
            done = "lunatic/tfs:entity.uranium_floor.pry.done",
        },
    },
    examine = {
        flavor = "A heavy olive-green deck plate rolled from solid uranium "
            .. "(284 kg/m2). It heavily attenuates vertical gamma radiation "
            .. "while irradiating anyone standing over it.",
    },
}
