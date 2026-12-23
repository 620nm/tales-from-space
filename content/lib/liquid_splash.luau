-- The splash liquid throws where it lands from the level above. The engine
-- says when (`liquid_fall` in `content/tuning.luau`); this says how it looks.
local liquid_splash = {}

local SPLASH_EFFECT = "lunatic/tfs:liquid_splash"

-- `matter.liquid_fall.done`: the burst, in the color of the puddle it lands
-- in. A liquid that draws nothing splashes nothing.
function liquid_splash.on_landed(ev: MatterLiquidFallDonePayload): ()
    if ev.color == nil then
        return
    end
    -- Weightless liquid hangs as beads and strikes nothing.
    if sim.matter.liquid_settling(ev.at) == "floating" then
        return
    end
    sim.visual.emit({ effect = SPLASH_EFFECT, at = ev.at, color = ev.color })
end

return liquid_splash
