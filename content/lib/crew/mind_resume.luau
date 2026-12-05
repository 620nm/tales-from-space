-- How a connecting player gets a Mind (engine docs/control/seat.md).
-- They resume their own character when the server allows it. A refusal
-- that can clear keeps them waiting and retries with a growing delay until
-- it resolves or they leave; a held reservation gets a bounded wait; a
-- refusal that cannot clear starts them over on a fresh Mind.

local mind_resume = {}
mind_resume.RETRY_TIMER = "lunatic/tfs:mind_resume_retry"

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

-- Each waiting player's retry backoff state, by `Player.key`: a later
-- occurrence restarts the player-scoped timer instead of starting another,
-- and disconnect cancels the timer automatically.
type Retry = { resumable: Mind?, delay: number, waited: number }
local retries: { [string]: Retry } = {}

function mind_resume.handle(ev: ParticipantMindNeededPayload): ()
    local participant, resumable = ev.participant, ev.resumable
    local key = participant.key
    if not holds(attempt(participant, resumable, 0)) then
        retries[key] = nil
        sim.timer.cancel({ scope = participant, id = mind_resume.RETRY_TIMER })
        return
    end
    retries[key] = { resumable = resumable, delay = RETRY_SECONDS, waited = 0 }
    sim.timer.schedule({
        id = mind_resume.RETRY_TIMER,
        scope = participant,
        delay_seconds = RETRY_SECONDS,
    })
end

function mind_resume.on_timer_fire(ev: TimerFirePayload): ()
    if ev.timer ~= mind_resume.RETRY_TIMER then
        return
    end
    local participant = ev.scope_player
    if participant == nil then
        return
    end
    local key = participant.key
    local retry = retries[key]
    if retry == nil then
        return
    end
    retry.waited += retry.delay
    retry.delay = math.min(retry.delay * 2, RETRY_CAP_SECONDS)
    if holds(attempt(participant, retry.resumable, retry.waited)) then
        sim.timer.schedule({
            id = mind_resume.RETRY_TIMER,
            scope = participant,
            delay_seconds = retry.delay,
        })
    else
        retries[key] = nil
    end
end

return mind_resume
