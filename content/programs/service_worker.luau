-- Engineering worker program: navigates through doors using held access,
-- picks up a wrench, and uses it on a canister when directed by bounded
-- decision events.
return {
    id = "service_worker",
    run_unwatched = true,
    mirror = { "target", "last_seen", "goal" },
    inputs = { "stage" },
    tree = {
        "selector",
        {
            "sequence",
            { "input", key = "stage", eq = "fetch_tool" },
            {
                "selector",
                {
                    "sequence",
                    { "sense", range = 1, kinds = { "wrench" } },
                    { "pick_up" },
                },
                { "every", 2, { "go_to_goal" } },
            },
        },
        {
            "sequence",
            { "input", key = "stage", eq = "use_tool" },
            {
                "selector",
                {
                    "sequence",
                    { "sense", range = 1, kinds = { "canister" } },
                    { "use" },
                },
                { "every", 2, { "go_to_goal" } },
            },
        },
        { "every", 5, { "signal", "lunatic/tfs:npc_worker_decide" } },
    },
}
