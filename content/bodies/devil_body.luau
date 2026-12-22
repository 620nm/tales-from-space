-- The devil's body plan; `content/mobs/devil.luau` is what maps place.
-- NOT PORTED, placeholders until it is balanced: height and mass.
local devil = require("@lib/devil")

local content = devil.plan({
    id = "devil_body",
    name = "devil",
    sprite = "devil",
    height_m = 2.5,
    mass_kg = 80,
    -- The health of tg's demon, the nearest mob it has
    -- (tgstation/code/modules/mob/living/basic/space_fauna/demon/demon.dm:31).
    max_health = 200,
})

if sim ~= nil then
    devil.install({ content.id, "devil" })
end

return content
