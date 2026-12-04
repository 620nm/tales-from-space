-- The copied spec pack toggles observer concealment at a body marker.
local handler = {}
local current_observer: Handle? = nil
local conceal_cleared = false

function handler.on_second(sim: any): ()
    local active_observer: Handle? = nil
    local marked_actor: Handle? = nil
    for _, mind in sim.query.minds() do
        local live, player = pcall(function(): any
            return mind.player
        end)
        if not live or player == nil then
            continue
        end
        local body = player.body
        local read = if body ~= nil then sim.body.read(body) else nil
        local tile = if body ~= nil then body.tile else nil
        if body == nil or read == nil then
            continue
        end
        if read.plan == "observer" and read.animate then
            active_observer = body
        elseif read.plan ~= "observer" and tile ~= nil and tile.x == 3 and tile.y == 2 then
            marked_actor = body
        end
    end

    if active_observer ~= current_observer then
        if current_observer ~= nil and conceal_cleared then
            sim.body.set_facts({ entity = current_observer, facts = { concealed = true } })
        end
        current_observer = active_observer
        conceal_cleared = false
    end
    if active_observer == nil then
        return
    end

    local should_clear = marked_actor ~= nil
    if should_clear ~= conceal_cleared then
        sim.body.set_facts({ entity = active_observer, facts = { concealed = not should_clear } })
        conceal_cleared = should_clear
    end
end

return handler
