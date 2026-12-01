-- Living observation uses the ghost picture with ordinary sight and hearing.
local content = {
    id = "room_observer",
    name = "observer",
    sprite = "ghost",
    visual_layer = "standing_mob",
    concealed = true,
    collides = false,
    acts = false,
    entity_class = "drifting",
    max_health = 100,
    hands = 0,
    capacities = {
        awake = { role = "consciousness", awake_below = 0.30, formula = { "const", 1 } },
    },
}

if sim ~= nil then
    local living_observe = require("@lib/living_observe")
    local observe = require("@lib/observe")
    sim.define("script_var", living_observe.STATE, { replicate = "server", private = true })
    sim.define("script_var", living_observe.TRACKED, { replicate = "server", private = true })
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.spawn.done", { kind = "react" }, observe.on_living_spawned)
end

return content
