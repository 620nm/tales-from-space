-- Staff leave their body for this observer (content/lib/observation/observe.luau). Its
-- granted `drift` lens sees concealed bodies; its own `concealed` fact hides
-- it from ordinary lenses. Its `spectator` crossing and `collides = false`
-- pass it through walls, while `acts = false` keeps world actions unavailable.
local content = {
    id = "observer",
    name = "observer",
    sprite = "ghost",
    visual_layer = "standing_mob",
    lens = "drift",
    concealed = true,
    collides = false,
    crossing = "spectator",
    acts = false,
    entity_class = "drifting",
    tags = { "lunatic/tfs:observer_body" },
    max_health = 100,
    capacities = {
        awake = { role = "consciousness", awake_below = 0.30, formula = { "const", 1 } },
    },
}

if sim ~= nil then
    local observe = require("@lib/observation/observe")
    sim.define("script_var", observe.LEFT, { replicate = "server", private = true })
    sim.define("script_var", observe.WAITING, { replicate = "server", private = true })
    sim.define("script_var", observe.GHOST_TRIPS, { replicate = "server", private = true })
    sim.define("tag", observe.BODY_TAG, {})
    sim.define("tag", observe.TRACKED_TAG, {})
    local cleanup_sweep = sim.define("sweep", observe.CLEANUP_SWEEP, {
        tag = observe.TRACKED_TAG,
        period_seconds = observe.SWEEP_SECONDS,
        page_size = 16,
        max_pages_per_tick = 2,
    })
    local policy_timer = sim.define("timer", observe.POLICY_TIMER, { scope = "round" })
    local return_timer = sim.define("timer", observe.RETURN_TIMER, { scope = "entity" })
    cleanup_sweep:handle("sweep.page", { kind = "react" }, observe.on_observer_sweep)
    policy_timer:handle("timer.fire", { kind = "react" }, observe.on_timer_fire)
    return_timer:handle("timer.fire", { kind = "react" }, observe.on_timer_fire)
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- A spawn answers the spawned plan, so the observer seats its asker here.
    behavior:handle("entity.spawn.done", { kind = "react" }, observe.on_spawned)
end

return content
