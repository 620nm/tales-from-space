-- The volumetric pump's multitool click defeats or re-engages its pressure limiters.
local pipe_alternate = require("@lib/pipe_alternate")

local content = {
    id = "volume_pump",
}

if sim ~= nil then
    pipe_alternate.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        {
            property = "overclocked",
            on_message = "lunatic/tfs:structures.volume_pump.limiters_off",
            off_message = "lunatic/tfs:structures.volume_pump.limiters_on",
            fallback_name = "volumetric pump",
        }
    )
end

return content
