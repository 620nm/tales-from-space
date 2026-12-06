-- What a refused open tells the one who tried: a held lid, or a dense open
-- state a body stands in the way of. The engine's other words (`reserved`, `no_landing`, `custody`)
-- may concern what is hidden inside, so they say nothing.

local actor_context = require("@lib/closets/actor_context")

local open_refusal = {}

local KEYS: { [string]: string } = {
	held = "lunatic/tfs:lib.closets.open_held",
	obstructed = "lunatic/tfs:lib.closets.open_blocked",
}

-- `container.open.done`: tell the actor of a refused open why, when the
-- reason is one a player may hear.
function open_refusal.tell(ev: ContainerOpenDonePayload): ()
	local actor = ev.actor
	if ev.result ~= "refused" or ev.reason == nil or actor == nil then
		return
	end
	local key = KEYS[ev.reason :: string]
	if key ~= nil then
		actor_context.send_message(actor, key)
	end
end

return open_refusal
