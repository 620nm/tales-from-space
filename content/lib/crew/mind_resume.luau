-- How a connecting player gets a Mind (engine docs/control/seat.md).
-- They resume their own character when the server allows it. A refusal
-- that can clear keeps them waiting and retries with a growing delay until
-- it resolves or they leave; a held reservation gets a bounded wait; a
-- refusal that cannot clear starts them over on a fresh Mind.

local mind_resume = {}

-- The first retry delay, doubled after each refused retry up to the cap.
local RETRY_SECONDS = 1
local RETRY_CAP_SECONDS = 8

-- How long a reserved body or saved body is waited for before the player
-- starts over on a fresh Mind.
local RESERVATION_WAIT_SECONDS = 30

-- Refusals the engine may lift while the player waits.
local TEMPORARY: { [string]: boolean } = {
    setup_pending = true,
    target_driven = true,
    no_open_instance = true,
    destination_staff_lease = true,
    staff_drive = true,
}

-- Refusals that can clear on their own, waited for only so long.
local RESERVED: { [string]: boolean } = {
    body_reservation = true,
    prior_reservation = true,
}

-- Refusals that mean the player is no longer waiting: left, or answered.
local SETTLED: { [string]: boolean } = {
    stale_player = true,
    destination_unavailable = true,
}

-- One attempt after `waited` seconds: resume, or start over when resuming
-- can never work or a reservation outlasted its wait.
local function attempt(participant: Player, resumable: Mind?, waited: number): string?
    local refusal = sim.control.attach_mind(participant, resumable)
    if refusal == nil or resumable == nil or TEMPORARY[refusal] or SETTLED[refusal] then
        return refusal
    end
    if RESERVED[refusal] and waited < RESERVATION_WAIT_SECONDS then
        return refusal
    end
    return sim.control.attach_mind(participant, nil)
end

local function holds(refusal: string?): boolean
    return refusal ~= nil and (TEMPORARY[refusal] == true or RESERVED[refusal] == true)
end

function mind_resume.handle(ev: ParticipantMindNeededPayload): ()
    local participant, resumable = ev.participant, ev.resumable
    if not holds(attempt(participant, resumable, 0)) then
        return
    end
    sim.spawn_task("round", function()
        local delay, waited = RETRY_SECONDS, 0
        repeat
            sim.sleep(delay)
            waited += delay
            delay = math.min(delay * 2, RETRY_CAP_SECONDS)
        until not holds(attempt(participant, resumable, waited))
    end)
end

return mind_resume
