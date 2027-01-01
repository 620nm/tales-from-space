-- Network boxes can host the station AI console or pair an android shell.
local hosts = {}

local NETWORK_BOXES: { string } = table.freeze({ "access_point", "apn" })

function hosts.is_network_box(prototype: string?): boolean
    return prototype ~= nil and table.find(NETWORK_BOXES, prototype) ~= nil
end

type Scope = "all" | "fitted"

-- Spawn and commissioning can precede the first network pass.
local function matches(box: Handle, scope: Scope): boolean
    if not box.alive or not hosts.is_network_box(box.prototype) then
        return false
    end
    if scope == "all" then
        return true
    end
    for _, part in sim.seat.contents(box, "parts") do
        if part.alive and (part.base or part.prototype) == "network_card" then
            return true
        end
    end
    return false
end

-- Only a complete site scan can establish that a box or body stands alone.
-- An empty list proves absence. Nil leaves the site unresolved.
function hosts.site_candidates(page: ThingPage): { Handle }?
    return if page.cut_short or page.next_cursor ~= nil then nil else page.rows
end

local function collect_boxes(scope: Scope, tile: TileAddress?): { Handle }?
    local boxes: { Handle } = {}
    for _, prototype in NETWORK_BOXES do
        local page = sim.query.things({
            center = tile,
            shape = if tile then { circle = { radius = 0 } } else nil,
            filter = { prototype = prototype, placement = if tile then "placed" else "either" },
        })
        local candidates = hosts.site_candidates(page)
        if candidates == nil then
            return nil
        end
        for _, box in candidates do
            if matches(box, scope) then
                boxes[#boxes + 1] = box
            end
        end
    end
    return boxes
end

function hosts.boxes(scope: Scope): { Handle }
    -- Commission no shell when either family may still contain a rival.
    return collect_boxes(scope, nil) or {}
end

function hosts.fitted_at(tile: TileAddress): { Handle }?
    return collect_boxes("fitted", tile)
end

function hosts.sole_box(tile: TileAddress): Handle?
    local boxes = hosts.fitted_at(tile)
    return if boxes and #boxes == 1 then boxes[1] else nil
end

-- Return the live online hub `LinkState` for an `access_point` or `apn`, or nil.
function hosts.is_online_hub(box: Handle?): LinkState?
    if box == nil or not box.alive or not hosts.is_network_box(box.base or box.prototype) then
        return nil
    end
    local link = sim.link_state(box)
    if
        link == nil
        or link.role ~= "hub"
        or link.suspended
        or link.state ~= "online"
        or link.mac == ""
    then
        return nil
    end
    return link
end

-- Verify `entity` is a live, viable, non-crit `station_ai` body with an animate Mind.
function hosts.is_live_station_ai(entity: Handle?): (Handle?, Mind?)
    if entity == nil or not entity.alive then
        return nil, nil
    end
    local mind = entity.mind
    if mind == nil or not mind.animate then
        return nil, nil
    end
    local body = sim.body.read(entity)
    if
        body == nil
        or body.plan ~= "station_ai"
        or not body.viable
        or not body.animate
        or table.find(body.thresholds, "crit") ~= nil
    then
        return nil, nil
    end
    return entity, mind
end

-- Return the live `station_ai` body and Mind hosted on online network box `box`.
function hosts.hosted_ai(box: Handle?): (Handle?, Mind?)
    if box == nil or hosts.is_online_hub(box) == nil then
        return nil, nil
    end
    local tile = box.tile
    if tile == nil or hosts.sole_box(tile) ~= box then
        return nil, nil
    end
    local page = sim.query.things({
        center = tile,
        shape = { circle = { radius = 0 } },
        filter = { kind = "body", placement = "placed" },
    })
    local candidates = hosts.site_candidates(page)
    if candidates == nil then
        return nil, nil
    end
    for _, candidate in candidates do
        local ai_body, ai_mind = hosts.is_live_station_ai(candidate)
        if ai_body ~= nil and ai_mind ~= nil then
            return ai_body, ai_mind
        end
    end
    return nil, nil
end

-- Return the online host box (`access_point` or `apn`) and link hosting `ai_body`.
function hosts.host_of(ai_body: Handle?): (Handle?, LinkState?)
    local live_body, _mind = hosts.is_live_station_ai(ai_body)
    if live_body == nil then
        return nil, nil
    end
    local tile = live_body.tile
    if tile == nil then
        return nil, nil
    end
    local box = hosts.sole_box(tile)
    local link = hosts.is_online_hub(box)
    if box == nil or link == nil then
        return nil, nil
    end
    return box, link
end

return table.freeze(hosts)
