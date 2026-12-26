-- What closing a closet takes in and when it refuses. The engine asks through
-- `container.closing`; the veto and the gather below are tg's `can_close`
-- and `take_contents` (`closets.dm:493-505,521-533,575-608`). The pack
-- enforces its own size and body count within the engine's seat cap.

local actor_context = require("@lib/closets/actor_context")
local data = require("@lib/closets/data")
local tray = require("@lib/closets/tray")

local closing = {}

-- The body a close in flight is meant to take in, per container, and who
-- closes it: only that actor's close honors the entry. The body may stand
-- beside the container (tg moves it onto the turf first, `closets.dm:1016-1018`);
-- an entry older than `data.entrant_seconds` is stale and ignored.
type PendingEntrant = { container: Handle, actor: Handle, body: Handle, tick: number }
local pending_entrants: { PendingEntrant } = {}

local function pending_index(container: Handle): number?
	local oldest = sim.tick() - sim.ticks(data.entrant_seconds)
	for index = #pending_entrants, 1, -1 do
		local pending = pending_entrants[index]
		if pending.tick < oldest then
			table.remove(pending_entrants, index)
		elseif pending.container == container then
			return index
		end
	end
	return nil
end

local function pending_entrant(container: Handle, actor: Handle): Handle?
	local index = pending_index(container)
	if index == nil or pending_entrants[index].actor ~= actor then
		return nil
	end
	return pending_entrants[index].body
end

local function forget_entrant(container: Handle): ()
	local index = pending_index(container)
	if index ~= nil then
		table.remove(pending_entrants, index)
	end
end

-- Records `body` as the entrant of the close `actor` is about to run on
-- `container`. False when this very body is already pending there: a repeated drag.
function closing.expect(container: Handle, actor: Handle, body: Handle): boolean
	if pending_entrant(container, actor) == body then
		return false
	end
	forget_entrant(container)
	pending_entrants[#pending_entrants + 1] = {
		container = container,
		actor = actor,
		body = body,
		tick = sim.tick(),
	}
	return true
end

-- What stands where a close takes from: the container's own tile, then its
-- tray's (`lib/closets/tray.luau`; tg's `close_loc`, `morgue.dm:156`), each
-- with whether it lies on the tray.
type Candidate = { entity: Handle, on_tray: boolean }
local function candidates(container: Handle): { Candidate }
	local found: { Candidate } = {}
	for _, entity in sim.query.range(assert(container.tile), 0, {}) do
		found[#found + 1] = { entity = entity, on_tray = false }
	end
	local tray_tile = tray.tile(container)
	if tray_tile ~= nil then
		for _, entity in sim.query.range(tray_tile, 0, {}) do
			found[#found + 1] = { entity = entity, on_tray = true }
		end
	end
	return found
end

-- Tg's `horizontal && density` (`closets.dm:501,583`): a standing body is
-- dense, a lying one is not. A rider on an open crate stands on its tile and
-- counts (`crates.dm:118-121`, `climbable.dm:110-129`).
local function is_horizontal(container: Handle): boolean
	local family = data.family_of(container.prototype)
	return family ~= nil and family.horizontal
end

-- Tg's `can_close` (`closets.dm:493-505`): another closet in the way, or a
-- standing mob a horizontal closet cannot take, on its own tile; one on its
-- tray's tile is taken in by `gather` instead. Returns the message key and
-- the name it says, or nil. `actor`'s pending entrant (`closing.expect`) is exempt
-- as pack judgment: tg has no standing self-hide (`closets.dm:990-991`), but
-- the pack's hide drag (`lib/body_drag.luau`) enters standing. `riders_leave`
-- skips the bodies riding `container`, for a click that knocks them off
-- first (`climbable.dm:48-59`).
local function refusal(container: Handle, actor: Handle, riders_leave: boolean): (string?, string?)
	local entrant = pending_entrant(container, actor)
	local horizontal = is_horizontal(container)
	for _, candidate in sim.query.range(assert(container.tile), 0, {}) do
		if candidate ~= container then
			local candidate_proto = candidate.prototype
			if data.family_of(candidate_proto) ~= nil then
				return "lunatic/tfs:lib.closets.close_blocked_closet",
					actor_context.subject_name(candidate, candidate_proto or "closet")
			end
			if horizontal and candidate ~= entrant then
				local readout = sim.body.read(candidate)
				if readout ~= nil
					and not (riders_leave and sim.is_supported_by(candidate, container))
					and readout.posture ~= "lying"
				then
					return "lunatic/tfs:lib.closets.close_blocked_large",
						actor_context.subject_name(container, container.prototype or "closet")
				end
			end
		end
	end
	return nil, nil
end
closing.refusal = refusal

-- Tells `actor` why a close would be refused, as tg does
-- (`closets.dm:497-498,502-503`); true when it would be. A veto cannot
-- send, so the writable segment that starts the close asks this first.
function closing.tell_refusal(actor: Handle, container: Handle, riders_leave: boolean): boolean
	local key, name = refusal(container, actor, riders_leave)
	if key == nil then
		return false
	end
	actor_context.send_message(actor, key, name)
	return true
end

function closing.veto(ev: ContainerClosingPayload)
	local key = refusal(ev.subject, ev.actor, false)
	if key ~= nil then
		forget_entrant(ev.subject)
	end
	return { canceled = key ~= nil }
end

-- A body plan needs a size within tg's insertion limit (`closets.dm:575-592`).
local function body_fits(readout: BodyRead): boolean
	local size = readout.containment_size
	return size ~= nil and size <= data.max_body_size
end

-- The pending entrant takes the first available place. Gather from the
-- holder tile in turf order (`closets.dm:521-531,563,575-608`), then the tray.
-- The entrant and tray bodies (`morgue.dm:157-167`) may stand.
-- `veto` or `on_closed` spends the entry so the veto can still see it.
function closing.gather(ev: ContainerClosingPayload)
	local container: Handle = ev.subject
	local entrant = pending_entrant(container, ev.actor)
	local held_contents: { Handle } = container.contents or {}
	local total = #held_contents
	local take: { Handle } = {}
	if total >= data.item_capacity then
		return { take = take }
	end
	local bodies = 0
	for _, held in held_contents do
		if sim.body.read(held) ~= nil then
			bodies += 1
		end
	end
	-- An entry can outlive a refused close briefly. Check its current tile.
	if entrant ~= nil and bodies < data.body_capacity and actor_context.adjacent(entrant, container) then
		local readout = sim.body.read(entrant)
		if readout ~= nil and body_fits(readout) then
			take[#take + 1] = entrant
			total += 1
			bodies += 1
		end
	end
	local horizontal = is_horizontal(container)
	for _, place in candidates(container) do
		local candidate = place.entity
		if candidate ~= container and candidate ~= entrant then
			if total >= data.item_capacity then
				break
			end
			if data.family_of(candidate.prototype) == nil then
				local readout = sim.body.read(candidate)
				if readout ~= nil then
					if bodies < data.body_capacity
						and body_fits(readout)
						and (place.on_tray or not (horizontal and readout.posture ~= "lying"))
					then
						take[#take + 1] = candidate
						bodies += 1
						total += 1
					end
				elseif candidate.kind == "item" then
					take[#take + 1] = candidate
					total += 1
				end
			end
		end
	end
	return { take = take }
end

-- Any settled close spends the pending entry (including obstructed closes).
function closing.on_closed(ev: ContainerCloseDonePayload)
	local container = ev.self
	if container ~= nil then
		forget_entrant(container)
	end
end

function closing.reset(): ()
	table.clear(pending_entrants)
end

return closing
