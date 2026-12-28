-- Shared map-marker selection. The engine supplies structure enumeration,
-- tile addresses and mob spawning; this file owns the pack's policy.
local arrivals = require("@lib/shuttles/arrivals")
local breathing = require("@lib/breathing")
local map_rules = require("@lib/rounds/map_rules")
local hosts = require("@lib/station_ai/hosts")
local roles = require("@lib/crew/roles")
local tile_key = require("@lib/tile_key")

local map_markers = {}

local MAX_WEIGHT = map_rules.MAX_WEIGHT
local EMPTY_FILTER: { string } = {}
table.freeze(EMPTY_FILTER)

local function marker_filter(marker: Handle, field: string, known: { [string]: boolean }?): { string }?
    local value = sim.field.get(marker, field)
    if value == nil or value == "" then
        return EMPTY_FILTER
    end
    return map_rules.parse_filter(value, known)
end

local function matches(tokens: { string }?, value: unknown): boolean
    if tokens == nil or #tokens == 0 then
        return tokens ~= nil
    end
    if type(value) ~= "string" then
        return false
    end
    for _, token in tokens do
        if token == value then
            return true
        end
    end
    return false
end

local WEIGHT_FIELD = "lunatic/tfs:marker_weight"
local JOBS_FIELD = "lunatic/tfs:marker_jobs"
local ROLES_FIELD = "lunatic/tfs:marker_roles"
local FALLBACK_FIELD = "lunatic/tfs:marker_fallback"
local ARRIVALS_FIELD = "lunatic/tfs:marker_arrivals"

local function weight(marker: Handle): number
    local value = sim.field.get(marker, WEIGHT_FIELD)
    if value == nil then
        value = 1
    end
    if type(value) ~= "number" or value < 0 or value > MAX_WEIGHT then
        return 0
    end
    return value
end

-- Only markers on the asked instance (the round's join instance unless a
-- spawn ask names one) answer. A marker on a seam map or a spec twin never
-- does, and no instance yet means no answer at all.
local function on_join(at: TileAddress?, join: MapInstance?): boolean
    return join ~= nil and at ~= nil and at.instance == join
end

-- Select one marker with one draw after summing eligible weights. Entity
-- enumeration is stable, so equal seeds and maps produce equal locations.
local function choose(
    definition: string,
    eligible: (Handle) -> boolean,
    stream: string
): TileAddress?
    local candidates: { { tile: TileAddress, weight: number } } = {}
    local total = 0
    local join = sim.join_instance()
    for _, marker in sim.query.all(definition) do
        local marker_weight = weight(marker)
        if marker_weight > 0 then
            local at = marker.tile
            if at ~= nil and on_join(at, join) and eligible(marker) then
                total += marker_weight
                candidates[#candidates + 1] = { tile = at, weight = marker_weight }
            end
        end
    end
    if total <= 0 then
        return nil
    end

    local pick = sim.random(stream) * total
    for _, candidate in candidates do
        if pick < candidate.weight then
            return candidate.tile
        end
        pick -= candidate.weight
    end
    return candidates[#candidates].tile
end

-- Whether the mapper marked this spawn as the general fallback:
-- the point a joiner lands on when nothing better fits.
function map_markers.is_fallback(marker: Handle): boolean
    return sim.field.get(marker, FALLBACK_FIELD) == true
end

-- Asks that answered empty this round, by player key: the joiner
-- is bodiless because no marker fit and none was authored fallback,
-- which is the mapper's fact to hear, not silence.
local refused: { [string]: boolean } = {}

-- Take (and clear) whether this player's spawn ask answered empty.
function map_markers.take_spawn_refusal(player_key: string): boolean
    local was = refused[player_key] == true
    refused[player_key] = nil
    return was
end

-- Tiles already given out this round, by `tile_key`: an unused
-- point beats a used one at the same tier, and a tile no body stands on
-- beats an occupied one, for cohort, late-join and respawn draws alike.
local used: { [string]: boolean } = {}

function map_markers.on_round_bootstrap(): ()
    table.clear(used)
    table.clear(refused)
end

function map_markers.reset_round_start_used(): ()
    table.clear(used)
end

function map_markers.on_round_end(): ()
    table.clear(used)
    table.clear(refused)
end

-- One weighted draw among same-tier candidates: unused and unoccupied
-- tiles first, then unoccupied, then any candidate (stacking is the last
-- resort when every marker is taken). The chosen tile is marked used.
type Candidate = { tile: TileAddress, weight: number, occupied: boolean }

type StationAiHost = { network_present: boolean, tile: TileAddress? }
type HubTile = { tile: TileAddress, count: number }

-- One network box is the host by construction. Multiple boxes need one
-- positive-weight, explicit `jobs = ai` marker on an unambiguous host tile.
local function station_ai_host(job: string?, join: MapInstance?): StationAiHost
    if job ~= "ai" then
        return { network_present = false, tile = nil }
    end

    local hubs: { [string]: HubTile } = {}
    local count = 0
    for _, hub in hosts.boxes("fitted") do
        local at = hub.tile
        if at == nil or not on_join(at, join) then
            continue
        end
        local key = tile_key.of(at)
        local current = hubs[key]
        if current == nil then
            hubs[key] = { tile = at, count = 1 }
            count += 1
        else
            current.count += 1
        end
    end
    if count == 0 then
        return { network_present = false, tile = nil }
    end
    if count == 1 then
        for _, hub in hubs do
            return { network_present = true, tile = if hub.count == 1 then hub.tile else nil }
        end
    end

    local selected_key: string? = nil
    for _, marker in sim.query.all("player_spawn") do
        local at = marker.tile
        if at == nil or not on_join(at, join) then
            continue
        end
        if weight(marker) <= 0 then
            continue
        end
        local marker_jobs = marker_filter(marker, JOBS_FIELD, roles.job_filter_tokens)
        if marker_jobs == nil or #marker_jobs == 0 or not matches(marker_jobs, "ai") then
            continue
        end
        local key = tile_key.of(at)
        local hub = hubs[key]
        if hub == nil then
            continue
        end
        if hub.count ~= 1 then
            return { network_present = true, tile = nil }
        end
        if selected_key ~= nil and selected_key ~= key then
            return { network_present = true, tile = nil }
        end
        selected_key = key
    end
    local selected = if selected_key ~= nil then hubs[selected_key] else nil
    return if selected == nil then { network_present = false, tile = nil } else {
        network_present = true,
        tile = selected.tile,
    }
end

-- Each draw consumes a private list. Compact its best tier into
-- the prefix already visited, preserving the draw order and weights.
local function draw(candidates: { Candidate }, stream: string): TileAddress?
    local pool_total = 0
    local best = 0
    local count = 0
    for index, candidate in candidates do
        local tier = if candidate.occupied then 0
            elseif used[tile_key.of(candidate.tile)] then 1
            else 2
        if tier < best then
            continue
        end
        if tier > best then
            count = 0
            pool_total = 0
            best = tier
        end
        count += 1
        if count ~= index then
            candidates[count] = candidate
        end
        pool_total += candidate.weight
    end
    if pool_total <= 0 then
        return nil
    end
    local pick = sim.random(stream) * pool_total
    local chosen = candidates[count].tile
    for index = 1, count do
        local candidate = candidates[index]
        if pick < candidate.weight then
            chosen = candidate.tile
            break
        end
        pick -= candidate.weight
    end
    used[tile_key.of(chosen)] = true
    return chosen
end

-- Nil rejects a malformed filter. Zero permits an authored fallback only.
local function job_tier(marker: Handle, job: string?, category: string?): number?
    local jobs = marker_filter(marker, JOBS_FIELD, roles.job_filter_tokens)
    if jobs == nil then
        return nil
    elseif #jobs == 0 then
        return 1
    elseif matches(jobs, job) then
        return 3
    elseif category ~= nil and matches(jobs, category) then
        return 2
    end
    return 0
end

-- `deck` tells the tiles of the arrivals ship to somebody who joins late.
local function pick_player_spawn(
    job: string?,
    default_role: string,
    join: MapInstance?,
    deck: arrivals.OnDeck?
): TileAddress?
    local ai_host = station_ai_host(job, join)
    if ai_host.network_present then
        local host = ai_host.tile
        if host ~= nil then
            used[tile_key.of(host)] = true
        end
        return host
    end

    local role: unknown = default_role
    local category = if type(job) == "string" then roles.category_by_id[job] else nil
    local best: { Candidate } = {}
    local best_score = -1
    local fallbacks: { Candidate } = {}
    for _, marker in sim.query.all("player_spawn") do
        local marker_weight = weight(marker)
        local at = marker.tile
        local arriving = sim.field.get(marker, ARRIVALS_FIELD) == true
        local answers = if arriving then deck ~= nil and at ~= nil and deck(at) else on_join(at, join)
        if marker_weight <= 0 or not answers then
            continue
        end
        -- Once a place is available, a worse job match on the join map
        -- cannot win or supply a fallback. Check arrivals for air first.
        local tier: number? = nil
        if not arriving and best_score >= 0 then
            tier = job_tier(marker, job, category)
            if tier == nil or tier == 0 or (role == default_role and tier < best_score) then
                continue
            end
        end
        local state = if at ~= nil then sim.tile_state(at) else nil
        if at == nil or state == nil or not state.walkable then
            continue
        end
        local occupied = state.body_occupied
        -- With the ship full, or no air aboard, a place on the join map is better.
        if arriving and (occupied or not breathing.is_fit(at)) then
            continue
        end
        local rank = tier or job_tier(marker, job, category)
        if rank == nil then
            continue
        end
        local marker_roles = marker_filter(marker, ROLES_FIELD, nil)
        if marker_roles == nil then
            continue
        end
        if not arriving and (best_score < 0 or rank == 1) and map_markers.is_fallback(marker) then
            if best_score < 0 then
                fallbacks[#fallbacks + 1] = { tile = at, weight = marker_weight, occupied = occupied }
            end
            if rank == 1 then
                continue
            end
        end
        if rank == 0 or (#marker_roles > 0 and not matches(marker_roles, role)) then
            continue
        end
        -- Only a non-default role outranks jobs.
        local score = rank
            + (if #marker_roles > 0 and role ~= default_role then 10 else 0)
            + (if arriving then 20 else 0)
        if score > best_score then
            best_score = score
            best = { { tile = at, weight = marker_weight, occupied = occupied } }
        elseif score == best_score then
            best[#best + 1] = { tile = at, weight = marker_weight, occupied = occupied }
        end
    end
    local chosen = draw(best, "map_markers.player_spawn")
    if chosen == nil then
        chosen = draw(fallbacks, "map_markers.player_spawn")
    end
    return chosen
end

-- Scored choice: a marker naming a non-default role outranks every
-- job tier (an antagonist is a role), then exact job, job category,
-- general; a late joiner's marker on the arrivals ship outranks them
-- all; the fallback-attributed marker answers only when no
-- tier fits. A marker whose filters do not parse never answers.
function map_markers.player_spawn(ev: RoundSpawnPayload, default_role: string): { at: TileAddress? }
    -- An ask naming its instance (a playtest handoff) is seated there.
    local join = if ev.map ~= nil then ev.map.instance else sim.join_instance()
    local chosen = pick_player_spawn(ev.tag, default_role, join, nil)
    if chosen == nil then
        if ev.mind ~= nil then
            local player = ev.mind.player
            if player ~= nil then
                refused[player.key] = true
            end
        end
        return {}
    end
    ev.at = chosen
    return { at = chosen }
end

-- Where somebody who joins a round in play arrives: aboard the arrivals ship,
-- wherever it is, else on the join map.
function map_markers.late_player_spawn(job: string, default_role: string): TileAddress?
    return pick_player_spawn(job, default_role, sim.join_instance(), arrivals.deck())
end

-- Where somebody who died on the way starts over: on the join map, on foot.
function map_markers.respawn_place(default_role: string): TileAddress?
    return pick_player_spawn(nil, default_role, sim.join_instance(), nil)
end

function map_markers.threat_location(): TileAddress?
    return choose("threat_spawn", function(_marker)
        return true
    end, "map_markers.threat_spawn")
end

-- A marker keeps its own entity so later round/gameplay handlers can enumerate
-- it. The handler is intentionally present: marker prototypes are scriptable
-- at map initialization even when their current policy needs no setup.
function map_markers.initialize(_ev: EntityInitializeDonePayload): () end

function map_markers.spawn_threat(definition: unknown): boolean
    if type(definition) ~= "string" or definition == "" then
        return false
    end
    local at = map_markers.threat_location()
    if at == nil then
        return false
    end
    sim.body.spawn({ plan = definition, at = at })
    return true
end

-- The mode's map rules (`map_rules`), their words keyed through `sim.msg`,
-- after whatever an earlier rule has answered.
function map_markers.validate_map(ev: MapValidatePayload): { diagnostics: { MapValidationDiagnostic }? }
    local function message(key: string): Message
        return sim.msg(key, {})
    end
    local rows = map_rules.fallback_spawn_rows(ev, message) or table.clone(ev.diagnostics)
    for _, row in map_rules.berth_rows(ev, message) do
        rows[#rows + 1] = row
    end
    return { diagnostics = rows }
end

return map_markers
