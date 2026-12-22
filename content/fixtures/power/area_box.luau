local area_box = require("@lib/power/area_box")

-- The open area box: parts in and out by hand, and the crowbar that closes
-- it into whatever they make (lib/power/area_box.luau).
local content = { id = "area_box" }

if sim ~= nil then
    area_box.register()
    local definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    definition:handle("interaction.use", { kind = "replace", route = "interact" }, area_box.use)
    definition:handle("structure.replace.done", { kind = "react" }, area_box.replaced)
    definition:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload)
        area_box.sync(ev.entity)
    end)
    -- A transfer's completion reaches its issuer, whichever box asked.
    sim.handle("entity.transfer.done", { kind = "react" }, area_box.transferred)
end

return content
