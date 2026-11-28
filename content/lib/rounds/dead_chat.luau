-- Dead speech is a declared channel in both modes. The engine keeps its
-- speech rules; this library only decides who receives dead chat.
local dead_chat = {}

local CHANNEL = "Dead"

dead_chat.line_routing = {
    channels = { CHANNEL },
    burst = 5,
    refill_seconds = 1,
    max_told = 256,
}

local function is_dead(body: Handle?): boolean
    if body == nil then
        return false
    end
    local ok, dead = pcall(function()
        local mind = body.mind
        local prior = if mind ~= nil then mind.prior else nil
        local read = sim.body.read(prior or body)
        return read ~= nil and not read.animate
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
                return row.mind.player.body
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
