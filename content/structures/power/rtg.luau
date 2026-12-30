-- Radioisotope thermoelectric generator (RTG): sealed steel-cased isotope
-- battery that converts live internal decay heat into steady electrical power.
--
-- Physics (`content/substances/radioactive/polonium.luau`, `content/lib/radiation/power.luau`):
--   * Core charge: `0.1 mol` (`21.0 g`) of polonium-210 (`30.246 kW/mol`) ->
--     `3024.6 W` thermal decay power at spawn -> `302.5 W` electrical at 10%
--     thermoelectric conversion efficiency (`output_w <= P_th` strictly).
--   * Casing: `40 kg/m2` carbon steel (~5 mm wall) stops 100% of Po-210's pure
--     alpha emission (`tau_alpha = 1400` per half-tile), giving exact `0 Sv/s`
--     outside the casing even in vacuum.
--   * Output tracks live remaining isotope moles and drops smoothly to `0 W`
--     (`idle` state) as the polonium decays into stable `lead` + `helium`.
return {
    id = "rtg",
    category = "power",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    output_w = 0,
    properties = {
        output_w = { read = { "script" }, write = { "script" } },
    },
    name_label = "lunatic/tfs:entity.rtg.name",
    name = "radioisotope thermoelectric generator",
    sprite = "rtg_idle",
    occupancy = { "sealed_machine" },
    script = "rtg",
    states = { "idle", "active" },
    state_sprites = {
        idle = "rtg_idle",
        active = "rtg_active",
    },
    volume_ml = 10000,
    contents = { polonium = 0.1 },
    shielding = {
        { material = "steel", kg_per_m2 = 40 },
    },
    examine = {
        flavor = "A finned steel radioisotope thermoelectric generator fueled "
            .. "by polonium-210. Turns alpha decay heat directly into steady "
            .. "electrical power behind a shielded casing.",
    },
}
