-- Dead speech is a declared channel in both modes. The engine keeps its
-- speech rules; this library only decides who receives dead chat.
local afterlife = require("@lib/rounds/afterlife")
local radio = require("@lib/radio")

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
    radio_scopes = radio.scopes,
}

local function is_dead_inner(body: Handle): boolean
    local read: BodyRead? = nil
    if body.kind ~= "body" then
        read = sim.body.read(body)
        if read == nil then
            return false
        end
    end

    local mind = body.mind
    if mind ~= nil then
        return not mind.animate or afterlife.looks_on(mind)
    end

    local snapshot = read or sim.body.read(body)
    return snapshot ~= nil and not snapshot.animate
end

-- A rider is dead when its character body is: `Mind.animate` reads the
-- reserved body (false once that body is gone), else the ridden one. Whoever
-- lost a body outright rides an observer with nothing reserved. A
-- steered entity that is no body (a staff-driven viewpoint) is never dead.
local function is_dead(body: Handle?): boolean
    if body == nil then
        return false
    end
    local ok, dead = pcall(is_dead_inner, body)
    return ok and dead
end

local function listener_body(mind: Mind): Handle?
    local player = mind.player
    return if player ~= nil then player.body else nil
end

function dead_chat.install(behavior: Definition): ()
    behavior:handle("participant.line", { kind = "transform", route = "lifecycle" }, function(ev)
        if not is_dead(ev.body) then
            return nil
        end

        local listeners: { { told: boolean } } = {}
        for index, row in ev.listeners do
            local ok, body = pcall(listener_body, row.mind)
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
