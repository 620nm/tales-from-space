-- How a connecting player gets a Mind (engine docs/control/seat.md).
-- They resume their own character when the server allows it. A refusal
-- that can clear (staff driving the body, a setup still pending) keeps
-- them waiting and retries on a cadence until it resolves or they leave;
-- one that cannot clear starts them over on a fresh Mind.

local mind_resume = {}

-- Seconds between retries while a temporary refusal holds the character.
local RETRY_SECONDS = 1

-- Refusals the engine may lift while the player waits.
local TEMPORARY: { [string]: boolean } = {
    setup_pending = true,
    target_driven = true,
    destination_staff_lease = true,
    staff_drive = true,
}

-- Refusals that mean the player is no longer waiting: left, or answered.
local SETTLED: { [string]: boolean } = {
    stale_player = true,
    destination_unavailable = true,
}

-- One attempt: resume, or start over when resuming can never work.
local function attempt(participant: Player, resumable: Mind?): string?
    local refusal = sim.control.attach_mind(participant, resumable)
    if refusal ~= nil and resumable ~= nil and not TEMPORARY[refusal] and not SETTLED[refusal] then
        return sim.control.attach_mind(participant, nil)
    end
    return refusal
end

local function holds(refusal: string?): boolean
    return refusal ~= nil and TEMPORARY[refusal] == true
end

function mind_resume.handle(ev: ParticipantMindNeededPayload): ()
    local participant, resumable = ev.participant, ev.resumable
    if not holds(attempt(participant, resumable)) then
        return
    end
    sim.spawn_task("round", function()
        repeat
            sim.sleep(RETRY_SECONDS)
        until not holds(attempt(participant, resumable))
    end)
end

return mind_resume
