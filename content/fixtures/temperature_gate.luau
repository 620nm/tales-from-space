-- The temperature gate's multitool click reverses its temperature comparator.
local pipe_alternate = require("@lib/pipe_alternate")

local content = {
    id = "temperature_gate",
}

if sim ~= nil then
    pipe_alternate.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        {
            property = "inverted",
            on_message = "lunatic/tfs:structures.temperature_gate.sensor_reversed",
            off_message = "lunatic/tfs:structures.temperature_gate.sensor_normal",
            fallback_name = "temperature gate",
        }
    )
end

return content
