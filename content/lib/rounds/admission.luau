-- Both modes check the verified profile before seating it. Only the
-- successful participant receives the operator's welcome.
local admission = {}

type Attempt = { key: string, connected: number, reserved: number }
type JoinPolicy = "open" | "allowlist" | "closed"
type RefusalKey = "lunatic/tfs:lib.admission.closed"
    | "lunatic/tfs:lib.admission.allowlist"
    | "lunatic/tfs:lib.admission.full"
type Decision = { reason: Message? }

-- The engine omits this key from both counts, including on reconnect.
-- Check membership before capacity so outsiders learn nothing about seats.
function admission.refusal(attempt: Attempt, policy: JoinPolicy, profiles: { string }, limit: number): RefusalKey?
    if policy == "closed" then
        return "lunatic/tfs:lib.admission.closed"
    end
    if policy == "allowlist" and table.find(profiles, attempt.key) == nil then
        return "lunatic/tfs:lib.admission.allowlist"
    end
    if limit > 0 and attempt.connected + attempt.reserved >= limit then
        return "lunatic/tfs:lib.admission.full"
    end
    return nil
end

local function decide(ev: ParticipantAdmitPayload): Decision
    local policy = sim.setting.get("lunatic/tfs:join_policy")
    if policy ~= "open" and policy ~= "allowlist" and policy ~= "closed" then
        error("invalid join_policy")
    end
    local limit = sim.setting.get("lunatic/tfs:population_limit")
    -- The host validates text items and returns a fresh array on each read.
    local profiles = if policy == "allowlist" then sim.setting.get("lunatic/tfs:allowed_profiles") else {}
    if type(limit) ~= "number" or type(profiles) ~= "table" then
        error("invalid admission settings")
    end
    local refusal = admission.refusal(ev, policy, profiles :: { string }, limit)
    if refusal ~= nil then
        return { reason = sim.msg(refusal, {}) }
    end
    return {}
end

local function welcome(ev: ParticipantJoinDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local text = sim.setting.get("lunatic/tfs:welcome_text")
    if type(text) ~= "string" or text == "" then
        return
    end
    local mind = ev.participant.mind
    if mind ~= nil then
        -- A gone recipient gets a fresh welcome on the next connection.
        sim.message.notify({
            audience = mind,
            message = sim.msg("lunatic/tfs:lib.admission.welcome", { text = text }),
        })
    end
end

function admission.install(behavior: Definition): ()
    behavior:handle("participant.admit", { kind = "replace", route = "lifecycle" }, decide)
    behavior:handle("participant.join.done", { kind = "react" }, welcome)
end

return admission
