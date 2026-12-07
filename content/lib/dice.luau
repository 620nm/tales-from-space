-- The one click every die answers: roll it in hand.
local dice = {}

-- A fresh action list per die; the `interaction.use` self handler it describes
-- rolls, sounds and tells the roller.
function dice.actions()
    return {
        {
            id = "roll",
            gesture = "self",
            route = "self_use",
            label = "lunatic/tfs:ui.affordance.roll",
        },
    }
end

function dice.report_landing(ev: ThrowLandDonePayload, message: Message): ()
    local roller = ev.thrower
    if roller ~= nil and table.find(sim.query.range(ev.at, 0, { visible_to = roller }), ev.entity) ~= nil then
        sim.message.send({ recipient = roller, message = message, seen_at = ev.at })
    end
end

return dice
