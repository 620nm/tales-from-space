-- The crowbar request and its successful forced-open response.
local door_pry = { REQUEST_ID = "lunatic/tfs:crowbar" }

function door_pry.done(ev: DoorOperationDonePayload): ()
    local actor = ev.actor
    if ev.forced
        and ev.request_id == door_pry.REQUEST_ID
        and ev.operation == "open"
        and ev.success
        and ev.open
        and actor ~= nil
    then
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:items.crowbar.the_door_gives_way", {}),
        })
    end
end

return door_pry
