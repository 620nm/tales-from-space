-- Perceived scent field emitted by living conscious humans. Walls block
-- spread, concealed bodies never emit, and readers only observe tiles in
-- their live sight or reveals.
return {
    id = "prey_scent",
    disclosure = "perceived",
    layers = {
        {
            id = "body",
            weight = 1.0,
            decay = 0.85,
            cadence_ms = 200,
            blocks = { opaque = true, dense = false },
            sources = {
                {
                    kinds = { "human" },
                    ignore_labels = { "Dead" },
                    capacity = { role = "consciousness", above = 0 },
                    weight = 1.0,
                    radius = 12,
                    falloff = 0.8,
                },
            },
        },
    },
}
