-- Capability probe program: requests through-wall sight and routes toward
-- a set goal so denied vs granted NPC definitions can be compared cleanly.
return {
    id = "grant_probe",
    run_unwatched = true,
    mirror = { "target", "last_seen", "goal" },
    tree = {
        "selector",
        {
            "sequence",
            { "every", 4, { "sense", range = 8, kinds = { "human" }, through_walls = true } },
            { "every", 2, { "approach" } },
        },
        { "every", 2, { "go_to_goal" } },
    },
}
