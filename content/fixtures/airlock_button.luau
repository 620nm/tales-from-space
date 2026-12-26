local controller = require("@lib/controller")

local content = { id = "airlock_button" }
if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:airlock_button", { prototype = content.id })
    def:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        sim.sound.play({ at = ev.at, sound = "click" })
        controller.press_button(ev.subject, ev.actor)
        return true
    end)
end
return content
