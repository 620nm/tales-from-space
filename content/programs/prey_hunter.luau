-- Hostile hunter program: attacks visible conscious humans, climbs the
-- shared prey_scent heatmap when out of sight, and asks Luau for bounded
-- goal decisions when idle.
return {
    id = "prey_hunter",
    run_unwatched = true,
    mirror = { "target", "last_seen", "goal", "heatmap" },
    inputs = { "hunt_mode" },
    tree = {
        "selector",
        {
            "sequence",
            {
                "every",
                4,
                {
                    "sense",
                    range = 8,
                    kinds = { "human" },
                    ignore_labels = { "Dead" },
                    capacity = { role = "consciousness", above = 0 },
                },
            },
            {
                "selector",
                { "sequence", { "every", 8, { "swing" } } },
                { "every", 2, { "approach" } },
            },
        },
        { "every", 4, { "heatmap_step", field = "prey_scent", mode = "climb", min = 0.01 } },
        { "every", 4, { "go_to_goal" } },
        { "every", 10, { "signal", "lunatic/tfs:npc_hunt_decide" } },
    },
}
