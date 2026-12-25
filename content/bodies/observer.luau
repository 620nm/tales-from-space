-- Staff leave their body for this observer (content/lib/observation/observe.luau). Its
-- granted `drift` lens sees concealed bodies; its own `concealed` fact hides
-- it from ordinary lenses. The `spectator` crossing permits movement through
-- occupied tiles, and `acts = false` keeps world actions unavailable.
local content = {
    id = "observer",
    name = "observer",
    sprite = "ghost",
    visual_layer = "standing_mob",
    lens = "drift",
    concealed = true,
    crossing = "spectator",
    occupancy = {},
    targetable = {},
    mass = false,
    acts = false,
    entity_class = "drifting",
    tags = { "lunatic/tfs:observer_body" },
    max_health = 100,
    capacities = {
        awake = { role = "consciousness", formula = { "const", 1 } },
    },
}

if sim ~= nil then
    local afterlife = require("@lib/rounds/afterlife")
    local observe = require("@lib/observation/observe")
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
    -- Somebody without a body is seated by the spawn itself.
    behavior:handle("entity.spawn.done", { kind = "react" }, function(ev: EntitySpawnDonePayload): ()
        if ev.seat then
            afterlife.on_observer(ev)
        else
            observe.on_spawned(ev)
        end
    end)
end

return content
