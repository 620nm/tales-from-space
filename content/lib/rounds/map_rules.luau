-- Pure map rules a mode answers `map.validate` with. No `sim`: the caller
-- supplies the keyed-message constructor, so specs load this as a pure
-- content module.
local hosts = require("@lib/station_ai/hosts")
local roles = require("@lib/crew/roles")
local spawn_rules = require("@lib/rounds/spawn_rules")

local map_rules = {}

local REFUSED: MapValidationSeverity = "error"
map_rules.NO_FALLBACK_SPAWN = "lunatic/tfs:lib.map_markers.no_fallback_spawn"
map_rules.UNWEIGHTED_FALLBACK = "lunatic/tfs:lib.map_markers.unweighted_fallback"
map_rules.NO_ROLE_SPAWN = "lunatic/tfs:lib.map_markers.no_role_spawn"
local DOUBTED: MapValidationSeverity = "warning"
map_rules.SAME_BERTH = "lunatic/tfs:lib.map_markers.same_berth"
map_rules.NO_GATE = "lunatic/tfs:lib.map_markers.no_gate"

local function mode_role(mode: string): string
    return if mode == "free_build" then "builder" else "crew"
end

local function key(placed: MapValidationPlacement, dx: number, dy: number): string
    return `{placed.reference.level_index}:{placed.at.x + dx}:{placed.at.y + dy}`
end

-- A placed property's value by key, or nil when the placement omits it.
local function placed_value(placed: MapValidationPlacement, property: string): unknown
    for _, prop in placed.properties do
        if prop.key == property then
            return prop.value
        end
    end
    return nil
end

local function placed_jobs(placed: MapValidationPlacement, role: string): { string }?
    return spawn_rules.jobs(placed_value(placed, "jobs"), placed_value(placed, "roles"), role)
end

-- Placed network boxes have a single device_link socket. An omitted
-- component fits its lowest tier, the network card.
function map_rules.playtest_roles(ev: MapValidatePayload): { PlaytestRole }
    local role = mode_role(ev.mode)
    local openings = spawn_rules.openings()
    for _, placed in ev.placements do
        if placed.reference.kind ~= "structure" then
            continue
        end
        if placed.id == "player_spawn" then
            local weight = spawn_rules.weight(placed_value(placed, "weight"))
            if weight <= 0 or placed_value(placed, "arrivals") == true then
                continue
            end
            local jobs = placed_jobs(placed, role)
            if jobs ~= nil then
                local fallback = placed_value(placed, "fallback") == true
                spawn_rules.offer(openings, jobs, fallback, key(placed, 0, 0))
            end
        elseif hosts.is_network_box(placed.id) then
            local card = placed_value(placed, "device_link_1")
            if card == nil or card == "network_card" then
                spawn_rules.host(openings, key(placed, 0, 0))
            end
        end
    end
    openings.available.ai = spawn_rules.ai_host(openings) ~= nil
    local options: { PlaytestRole } = {}
    for _, spec in roles.list do
        if openings.available[spec.id] then
            options[#options + 1] = { id = spec.id, label = spec.label }
        end
    end
    return options
end

-- The station's default job can find its own ground. An unassigned
-- builder still needs an authored marker. A selected job stands alone.
function map_rules.fallback_spawn_rows(
    ev: MapValidatePayload,
    message: (string) -> Message,
    options: { PlaytestRole }?
): { MapValidationDiagnostic }?
    local requested = ev.playtest_role
    if requested ~= nil then
        local choices = options or map_rules.playtest_roles(ev)
        for _, option in choices do
            if requested == option.id then
                return nil
            end
        end
        local rows = table.clone(ev.diagnostics)
        rows[#rows + 1] = { severity = REFUSED, message = message(map_rules.NO_ROLE_SPAWN) }
        return rows
    end
    local role = mode_role(ev.mode)
    local severity = if role == "crew" and roles.fallback ~= "" then DOUBTED else REFUSED
    local unweighted: { MapValidationDiagnostic } = {}
    for _, placed in ev.placements do
        if placed.reference.kind ~= "structure" or placed.id ~= "player_spawn" then
            continue
        end
        if placed_value(placed, "fallback") ~= true or placed_value(placed, "arrivals") == true then
            continue
        end
        local jobs = placed_jobs(placed, role)
        if jobs == nil or #jobs > 0 then
            continue
        end
        if spawn_rules.weight(placed_value(placed, "weight")) > 0 then
            return nil
        end
        unweighted[#unweighted + 1] = {
            severity = severity,
            message = message(map_rules.UNWEIGHTED_FALLBACK),
            placement = placed.reference,
            property = "weight",
        }
    end
    local rows = table.clone(ev.diagnostics)
    if #unweighted == 0 then
        rows[#rows + 1] = { severity = severity, message = message(map_rules.NO_FALLBACK_SPAWN) }
    end
    for _, row in unweighted do
        rows[#rows + 1] = row
    end
    return rows
end

-- What puts a shuttle's controls offline: two consoles for one berth, or one
-- with no gate door or tank on the tile beside it (docs/SHUTTLE-ROUTES.md). A
-- warning each: the rest of the map plays.
function map_rules.berth_rows(ev: MapValidatePayload, message: (string) -> Message): { MapValidationDiagnostic }
    local gates: { [string]: true } = {}
    for _, placed in ev.placements do
        if placed.id == "airlock" or placed.id == "stationary_tank" then
            gates[key(placed, 0, 0)] = true
        end
    end
    local rows: { MapValidationDiagnostic } = {}
    local seen: { [string]: true } = {}
    for _, placed in ev.placements do
        if placed.id ~= "berth_console" then
            continue
        end
        local wrong: string? = nil
        local berth = placed.state or ""
        if seen[berth] then
            wrong = map_rules.SAME_BERTH
        elseif not (gates[key(placed, 1, 0)] or gates[key(placed, -1, 0)] or gates[key(placed, 0, 1)] or gates[key(placed, 0, -1)]) then
            wrong = map_rules.NO_GATE
        end
        seen[berth] = true
        if wrong then
            rows[#rows + 1] = { severity = DOUBTED, message = message(wrong), placement = placed.reference }
        end
    end
    return rows
end

return map_rules
