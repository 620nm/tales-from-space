-- Dead speech is a declared channel in both modes. The engine keeps its
-- speech rules; this library only decides who receives dead chat.
local dead_chat = {}

local CHANNEL = "Dead"

dead_chat.line_routing = {
    channels = { CHANNEL },
    burst = 5,
    refill_seconds = 1,
    max_told = 256,
    -- The line grammar: a leading `;` keys the radio, `#` whispers.
    radio_prefix = ";",
    whisper_prefix = "#",
}

-- A rider is dead when its character body is: `Mind.animate` reads the
-- reserved body (false once that body is gone), else the ridden one. A
-- steered entity that is no body (a staff-driven viewpoint) is never dead.
local function is_dead(body: Handle?): boolean
    if body == nil then
        return false
    end
    local ok, dead = pcall(function()
        local read = sim.body.read(body)
        if read == nil then
            return false
        end
        local mind = body.mind
        if mind ~= nil then
            return not mind.animate
        end
        return not read.animate
    end)
    return ok and dead
end

function dead_chat.install(behavior: Definition): ()
    behavior:handle("participant.line", { kind = "transform", route = "lifecycle" }, function(ev)
        if not is_dead(ev.body) then
            return nil
        end

        local listeners: { { told: boolean } } = {}
        for index, row in ipairs(ev.listeners) do
            local ok, body = pcall(function()
                local player = row.mind.player
                return if player ~= nil then player.body else nil
            end)
            listeners[index] = { told = ok and is_dead(body) }
        end
        return {
            speak = false,
            channel = CHANNEL,
            listeners = listeners,
        }
    end)
end

return dead_chat
