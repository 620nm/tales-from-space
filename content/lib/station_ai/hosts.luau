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

function hosts.boxes(scope: Scope): { Handle }
    local boxes: { Handle } = {}
    for _, prototype in NETWORK_BOXES do
        for _, box in sim.query.all(prototype) do
            if matches(box, scope) then
                boxes[#boxes + 1] = box
            end
        end
    end
    return boxes
end

function hosts.sole_box(tile: TileAddress): Handle?
    local sole: Handle? = nil
    for _, box in sim.query.range(tile, 0, {}) do
        if matches(box, "fitted") then
            if sole ~= nil then
                return nil
            end
            sole = box
        end
    end
    return sole
end

return table.freeze(hosts)
