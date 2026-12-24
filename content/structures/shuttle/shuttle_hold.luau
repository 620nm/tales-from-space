-- A bolted 1,000 L cargo vessel. The two transfer arms meet it at its forward flange.
return {
    id = "shuttle_hold",
    entity_class = "installed",
    visual_layer = "large_object",
    name_label = "lunatic/tfs:entity.shuttle_hold.name",
    name = "tanker manifold",
    sprite = "shuttle_manifold_empty",
    fixture = "Canister",
    occupancy = { "structure" },
    states = { "anchored" },
    properties = {
        unlimited = { read = { "script" } },
        valve_open = { read = { "script" } },
    },
    canister = {
        phases = { "liquid" },
        volume_l = 1000,
        rated_kpa = 2500,
        rate_lps = 10,
        max_rate_lps = 50,
        rate_step_lps = 1,
        relief_kpa = 1200,
        relief_rate_lps = 20,
        gauge = {
            below_band = "empty",
            bands = {
                { at = 1e-6, band = "nearly_empty" },
                { at = 0.25, sprite = "shuttle_manifold_quarter", band = "low" },
                { at = 0.50, sprite = "shuttle_manifold_half", band = "holding" },
                { at = 0.75, sprite = "shuttle_manifold_three_quarters", band = "holding" },
                { at = 1.00, sprite = "shuttle_manifold_full", band = "full" },
            },
        },
    },
}
