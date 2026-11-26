-- Pure map rules a mode answers `map.validate` with. No `sim`: the caller
-- supplies the keyed-message constructor, so specs load this as a pure
-- content module.
local map_rules = {}

-- The largest marker weight the placement schema admits.
map_rules.MAX_WEIGHT = 1000000
local REFUSED: MapValidationSeverity = "error"
map_rules.NO_FALLBACK_SPAWN = "lunatic/tfs:lib.map_markers.no_fallback_spawn"
map_rules.UNWEIGHTED_FALLBACK = "lunatic/tfs:lib.map_markers.unweighted_fallback"

-- A placed property's value by key, or nil when the placement omits it.
local function placed_value(placed: MapValidationPlacement, key: string): unknown
    for _, prop in placed.properties do
        if prop.key == key then
            return prop.value
        end
    end
    return nil
end

-- The runtime marker weight (`map_markers` `weight`): absent is 1; a
-- non-number or out-of-range value is 0, never chosen.
local function placed_weight(placed: MapValidationPlacement): number
    local value = placed_value(placed, "weight")
    if value == nil then
        return 1
    end
    if type(value) ~= "number" or value < 0 or value > map_rules.MAX_WEIGHT then
        return 0
    end
    return value
end

-- A map needs a player spawn marked as the general fallback with a positive
-- weight, so no joiner is left without a body. Nil when one exists;
-- otherwise the prior rows plus a map-wide row, or one row per fallback
-- marker weighted 0, at its weight.
function map_rules.fallback_spawn_rows(
    ev: MapValidatePayload,
    message: (string) -> Message
): { MapValidationDiagnostic }?
    local unweighted: { MapValidationDiagnostic } = {}
    for _, placed in ev.placements do
        if placed.reference.kind ~= "structure" or placed.id ~= "player_spawn" then
            continue
        end
        if placed_value(placed, "fallback") ~= true then
            continue
        end
        if placed_weight(placed) > 0 then
            return nil
        end
        table.insert(unweighted, {
            severity = REFUSED,
            message = message(map_rules.UNWEIGHTED_FALLBACK),
            placement = placed.reference,
            property = "weight",
        })
    end
    local rows = table.clone(ev.diagnostics)
    if #unweighted == 0 then
        table.insert(rows, { severity = REFUSED, message = message(map_rules.NO_FALLBACK_SPAWN) })
    end
    for _, row in unweighted do
        table.insert(rows, row)
    end
    return rows
end

return map_rules
