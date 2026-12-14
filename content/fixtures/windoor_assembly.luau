-- Both windoor frames answer tools here; lib/access/windoor_assembly.luau
-- owns the ladder and hears each frame's replacement answer.
local windoor_assembly = require("@lib/access/windoor_assembly")

local content = { id = "windoor_assembly" }

if sim ~= nil then
    windoor_assembly.register()
    local loose = sim.define("behavior", "lunatic/tfs:" .. windoor_assembly.LOOSE, { prototype = windoor_assembly.LOOSE })
    loose:handle("interaction.use", { kind = "replace", route = "interact" }, windoor_assembly.loose_use)
    loose:handle("structure.replace.done", { kind = "react" }, windoor_assembly.replaced)
    loose:handle("examine.lines", { kind = "transform" }, windoor_assembly.examine_lines)

    local anchored =
        sim.define("behavior", "lunatic/tfs:" .. windoor_assembly.ANCHORED, { prototype = windoor_assembly.ANCHORED })
    anchored:handle("interaction.use", { kind = "replace", route = "interact" }, windoor_assembly.anchored_use)
    anchored:handle("structure.replace.done", { kind = "react" }, windoor_assembly.replaced)
    anchored:handle("examine.lines", { kind = "transform" }, windoor_assembly.examine_lines)
end

return content
