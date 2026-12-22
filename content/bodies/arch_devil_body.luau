-- The arch devil's body plan; `content/mobs/arch_devil.luau` is what maps place.
-- NOT PORTED, placeholders until it is balanced: height, mass and health.
local devil = require("@lib/devil")

local content = devil.plan({
    id = "arch_devil_body",
    name = "arch devil",
    sprite = "arch_devil",
    height_m = 3.0,
    mass_kg = 160,
    max_health = 400,
})

if sim ~= nil then
    devil.install({ content.id, "arch_devil" })
end

return content
