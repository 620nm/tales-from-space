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
    local refusal = sim.control.attach_mind({ player = participant, mind = resumable })
    if refusal == nil or resumable == nil or TEMPORARY[refusal] or SETTLED[refusal] then
        return refusal
    end
    if RESERVED[refusal] and waited < RESERVATION_WAIT_SECONDS then
        return refusal
    end
    return sim.control.attach_mind({ player = participant, mind = nil })
end

local function holds(refusal: string?): boolean
    return refusal ~= nil and (TEMPORARY[refusal] == true or RESERVED[refusal] == true)
end

-- Each waiting player's one retry loop, by `Player.key`: a later
-- occurrence restarts the running loop's wait instead of starting another.
type Retry = { resumable: Mind?, delay: number, waited: number }
local retries: { [string]: Retry } = {}

function mind_resume.handle(ev: ParticipantMindNeededPayload): ()
    local participant, resumable = ev.participant, ev.resumable
    local key = participant.key
    if not holds(attempt(participant, resumable, 0)) then
        retries[key] = nil
        return
    end
    local running = retries[key]
    if running then
        running.resumable, running.delay, running.waited = resumable, RETRY_SECONDS, 0
        return
    end
    local retry: Retry = { resumable = resumable, delay = RETRY_SECONDS, waited = 0 }
    retries[key] = retry
    sim.spawn_task("round", function()
        repeat
            sim.sleep(retry.delay)
            if retries[key] ~= retry then
                return
            end
            retry.waited += retry.delay
            retry.delay = math.min(retry.delay * 2, RETRY_CAP_SECONDS)
        until not holds(attempt(participant, retry.resumable, retry.waited))
        retries[key] = nil
    end)
end

return mind_resume
