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
    tags = { "lunatic/tfs:observer_body" },
    max_health = 100,
    capacities = {
        awake = { role = "consciousness", awake_below = 0.30, formula = { "const", 1 } },
    },
}

if sim ~= nil then
    local living_observe = require("@lib/observation/living")
    local observe = require("@lib/observation/observe")
    sim.define("script_var", living_observe.STATE, { replicate = "server", private = true })
    local step_timer = sim.define("timer", living_observe.STEP_TIMER, { scope = "entity" })
    step_timer:handle("timer.fire", { kind = "react" }, living_observe.on_timer_fire)
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.spawn.done", { kind = "react" }, observe.on_living_spawned)
end

return content
