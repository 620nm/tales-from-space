-- Speaks for a spot in the open where a ship is about to set down: a script
-- reaches only the tiles round the thing it runs on, and a spot has no console.
-- Nobody sees, takes, pulls, hits or covers it. The landing itself never waits
-- for it (content/lib/shuttles/set_down.luau).
local content = {
    id = "landing_beacon",
    name = "landing beacon",
    sprite = "ghost",
    visual_layer = "standing_mob",
    concealed = true,
    crossing = "spectator",
    occupancy = {},
    targetable = {},
    mass = false,
    acts = false,
    entity_class = "drifting",
    max_health = 100,
    capacities = {
        awake = { role = "consciousness", formula = { "const", 1 } },
    },
}

if sim ~= nil then
    local set_down = require("@lib/shuttles/set_down")
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.spawn.done", { kind = "react" }, set_down.laid)
end

return content
