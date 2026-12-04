-- The copied spec pack grants one marked viewer the concealed sight lens.
local handler = {}
local current_viewer: Handle? = nil

function handler.on_second(sim: any): ()
    local marked_viewer: Handle? = nil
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
        if body ~= nil and read ~= nil and tile ~= nil and read.plan ~= "observer"
            and tile.x == 1 and tile.y == 2
        then
            marked_viewer = body
            break
        end
    end

    if marked_viewer == current_viewer then
        return
    end
    if current_viewer ~= nil then
        sim.body.set_facts({ entity = current_viewer, facts = { lens = false } })
    end
    if marked_viewer ~= nil then
        sim.body.set_facts({ entity = marked_viewer, facts = { lens = "drift" } })
    end
    current_viewer = marked_viewer
end

return handler
