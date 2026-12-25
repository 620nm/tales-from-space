-- APLU MK-I "Ripley" exosuit body plan.
-- Pinned tgstation 5ee81d694bd1f15bb4f39e3da49918ead35de4ca:
--   code/modules/vehicles/mecha/working/ripley.dm:3-4,7,10,20,25-26,44,46-53,290.
local content = {
    id = "ripley",
    lens = "sensor",
    entity_class = "outfitted",
    visual_layer = "standing_mob",
    name = 'APLU MK-I "Ripley"', -- working/ripley.dm:3
    sprite = "ripley", -- working/ripley.dm:4
    appearance = { open = "ripley_open" },
    playable = false,
    crossing = "walk",
    occupancy = { "mob" },
    height_m = 2.4,
    -- Larger than human-sized bodies (MOB_SIZE_HUMAN = 2) so it never fits in lockers.
    containment_size = 4,
    motion_response = {
        mass = 250.0,
        restitution = 0.1,
        friction = 0.9,
        half_extent = 0.4,
        public_contacts = true,
    },
    max_health = 200, -- working/ripley.dm:10
    tags = { "lunatic/tfs:ripley_exosuit" },
    thresholds = {
        { id = "destroyed", property = "health", at_most = 0 },
    },
    capacities = {
        awake = { role = "consciousness", formula = { "const", 1 } },
    },
    -- working/ripley.dm:44 sets `slow_pressure_step_in = 2` (200 ms normal step).
    pace = { base_ms = 200 },
    -- Approximates melee = 40 / laser = 10 / fire = 100 / acid = 100 (working/ripley.dm:46-53)
    -- with synthetic hull immunity to oxy/tox until per-type innate armor lands.
    pool_coeff = { brute = 0.6, burn = 0.9, oxy = 0, tox = 0 },
    graspers = { "equipment" },
    storage = { seat = "cargo" },
    seats = {
        cockpit = { layout = "single" },
        equipment = { layout = "single", wields = true, shows = true },
        cargo = { layout = "list", cap = 15 }, -- working/ripley.dm:290
    },
    -- Open canopy (no IS_ENCLOSED flag, working/ripley.dm:20): pilot sees, speaks, and hears.
    enclosure = {
        seat = "cockpit",
        body_capacity = 1,
        max_body_size = 2,
        occupant_sight = true,
        occupant_speech = true,
        occupant_hearing = true,
    },
}

if sim ~= nil then
    local ripley = require("@lib/mecha/ripley")
    ripley.install("ripley_mki", content.id)
end

return content
