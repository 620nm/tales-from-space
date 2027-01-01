-- In the copied spec pack, seat a player standing on (4, 1) into a second
-- human body at (3, 1) so `lunatic/tfs:body_gib` can destroy the second body while
-- `mind.prior` still points at the living body on (4, 1) (L-A).
local handler = {}
local spawned = false
local seated = false

function handler.on_second(sim: any): ()
    if seated then
        return
    end
    for _, mind in sim.query.minds({ current = true }) do
        local live, player = pcall(function(): any
            return mind.player
        end)
        if not live or player == nil then
            continue
        end
        local body = player.body
        local read = if body ~= nil then sim.body.read(body) else nil
        local tile = if body ~= nil then body.tile else nil
        if body == nil or read == nil or tile == nil then
            continue
        end
        if read.plan == "human" and read.animate and tile.x == 4 and tile.y == 1 then
            local marker = sim.query.things({ filter = { prototype = "player_spawn" }, limit = 1 }).rows[1]
            local at = if marker ~= nil then marker.tile else nil
            if at == nil then
                return
            end
            if not spawned then
                spawned = true
                sim.body.spawn({ plan = "human", at = at })
                return
            end
            for _, candidate in sim.query.things({
                center = at,
                shape = { circle = { radius = 0 } },
                filter = { kind = "body", placement = "placed" },
            }).rows do
                local cand_read = sim.body.read(candidate)
                if cand_read ~= nil and cand_read.plan == "human" and candidate.mind == nil then
                    if sim.control.seat({ mind = mind, entity = candidate }) then
                        seated = true
                    end
                    return
                end
            end
        end
    end
end

return handler
