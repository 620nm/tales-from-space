-- Respawn eligibility policy for the pack's modes.
-- Native safety guards run first; the engine then asks one `round.respawn`
-- transform per mode.
export type Policy = "inanimate" | "uncontrollable" | "never"

type Predicate = (ev: RoundRespawnPayload) -> boolean

local POLICIES: { [string]: Predicate } = {
    inanimate = function(ev: RoundRespawnPayload): boolean
        return not ev.animate
    end,
    uncontrollable = function(ev: RoundRespawnPayload): boolean
        if not ev.animate then
            return true
        end
        if ev.controllable then
            return false
        end
        if ev.character ~= nil then
            local body = sim.body.read(ev.character)
            if body ~= nil then
                local unconscious = false
                for _, id in body.thresholds do
                    if id == "crit" or id == "dead" or id == "undone" then
                        return true
                    elseif id == "unconscious" then
                        unconscious = true
                    end
                end
                if unconscious then
                    return false
                end
            end
        end
        return true
    end,
    never = function(_ev: RoundRespawnPayload): boolean
        return false
    end,
}

local respawn = {}

function respawn.allows(policy: Policy, ev: RoundRespawnPayload): boolean
    local predicate = POLICIES[policy]
    if predicate == nil then
        error("unknown respawn policy: " .. tostring(policy))
    end
    return predicate(ev)
end

function respawn.install(behavior: Definition, policy: Policy, has_spawn: (() -> boolean)?): ()
    local predicate = POLICIES[policy]
    if predicate == nil then
        error("unknown respawn policy: " .. tostring(policy))
    end
    behavior:handle(
        "round.respawn",
        { kind = "transform", route = "lifecycle" },
        function(ev: RoundRespawnPayload): { allowed: boolean }
            -- Native replacement removes the prior body before asking round.spawn.
            return { allowed = predicate(ev) and (has_spawn == nil or has_spawn()) }
        end
    )
end

return respawn
