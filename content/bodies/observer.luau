-- Staff leave their body for this observer (content/lib/observe.luau). Its
-- granted `drift` lens sees concealed bodies through walls, while `concealed`
-- hides it from ordinary lenses. It has no parts or hands and never dies.
local content = {
    id = "observer",
    name = "observer",
    sprite = "ghost",
    visual_layer = "standing_mob",
    lens = "drift",
    concealed = true,
    observer = true,
    max_health = 100,
    hands = 0,
    capacities = {
        awake = { role = "consciousness", awake_below = 0.30, formula = { "const", 1 } },
    },
}

if sim ~= nil then
    local observe = require("@lib/observe")
    sim.define("script_var", observe.LEFT, { replicate = "server", private = true })
    sim.define("script_var", observe.WAITING, { replicate = "server", private = true })
    sim.define("script_var", observe.TRACKED, { replicate = "server", private = true })
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- A spawn answers the spawned plan, so the observer seats its asker here.
    behavior:handle("entity.spawn.done", { kind = "react" }, observe.on_spawned)
end

return content
