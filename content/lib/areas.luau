-- Live area lookup helpers (`sim.area` wrappers, tg `code/__HELPERS/game.dm:4-9`
-- `get_area_name` parity): covering areas, primary display area/name, tag checks,
-- distinct tags, and bounded first-tile lookup for tagged areas.
-- Prototype-safe: no top-level `sim.define`, and every entry guards `sim == nil`.

local areas = {}

local SEAM_TAG = "seam"
local AREA_PAGE_LIMIT = 8
local MAX_AREA_PAGES = 16

local function area_has_tag(area: AreaRead, wanted: string): boolean
    for _, tag in area.tags do
        if tag == wanted then
            return true
        end
    end
    return false
end

local function primary_of(target: TileAddress | Handle): AreaRead?
    if sim == nil then
        return nil
    end
    local list = sim.area.at(target)
    if #list == 0 then
        return nil
    end
    for _, area in list do
        if not area_has_tag(area, SEAM_TAG) then
            return area
        end
    end
    return list[1]
end

function areas.at(target: TileAddress | Handle): { AreaRead }
    if sim == nil then
        return {}
    end
    return sim.area.at(target)
end

function areas.primary(target: TileAddress | Handle): AreaRead?
    return primary_of(target)
end

function areas.name(target: TileAddress | Handle): string?
    local primary = primary_of(target)
    return if primary ~= nil then primary.name else nil
end

function areas.has_tag(target: TileAddress | Handle, tag: string): boolean
    if sim == nil then
        return false
    end
    for _, area in sim.area.at(target) do
        if area_has_tag(area, tag) then
            return true
        end
    end
    return false
end

function areas.tags(target: TileAddress | Handle): { string }
    if sim == nil then
        return {}
    end
    local seen: { [string]: boolean } = {}
    local out: { string } = {}
    for _, area in sim.area.at(target) do
        for _, tag in area.tags do
            if not seen[tag] then
                seen[tag] = true
                out[#out + 1] = tag
            end
        end
    end
    table.sort(out)
    return out
end

function areas.first_tile(instance: MapInstance, tag: string): TileAddress?
    if sim == nil then
        return nil
    end
    local cursor: QueryCursor? = nil
    for page_index = 1, MAX_AREA_PAGES do
        local page = if page_index == 1
            then sim.area.list({ instance = instance, tag = tag, limit = AREA_PAGE_LIMIT })
            else sim.area.list({ after = cursor, limit = AREA_PAGE_LIMIT })
        for _, area in page.rows do
            local tiles = sim.query.tiles({ shape = { area = area.ref }, limit = 1 })
            local first = tiles.rows[1]
            if first ~= nil then
                return first
            end
        end
        cursor = page.next_cursor
        if cursor == nil then
            return nil
        end
    end
    return nil
end

return table.freeze(areas)
