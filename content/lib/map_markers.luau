-- Shared map-marker selection. The engine supplies structure enumeration,
-- tile addresses and mob spawning; this file owns the pack's policy.
local arrivals = require("@lib/shuttles/arrivals")
local breathing = require("@lib/breathing")
local fallback_spawn = require("@lib/rounds/fallback_spawn")
local map_rules = require("@lib/rounds/map_rules")
local hosts = require("@lib/station_ai/hosts")
local roles = require("@lib/crew/roles")
local shift = require("@lib/shift")
local spawn_rules = require("@lib/rounds/spawn_rules")
local tile_key = require("@lib/tile_key")

local map_markers = {}

local WEIGHT_FIELD = "lunatic/tfs:marker_weight"
local JOBS_FIELD = "lunatic/tfs:marker_jobs"
local ROLES_FIELD = "lunatic/tfs:marker_roles"
local FALLBACK_FIELD = "lunatic/tfs:marker_fallback"
local ARRIVALS_FIELD = "lunatic/tfs:marker_arrivals"
local PLAYER_MARKER_PAGE = 256

local function weight(marker: Handle): number
    return spawn_rules.weight(sim.field.get(marker, WEIGHT_FIELD))
end

local function marker_jobs(marker: Handle, role: string): { string }?
    local jobs = sim.field.get(marker, JOBS_FIELD)
    return spawn_rules.jobs(jobs, sim.field.get(marker, ROLES_FIELD), role)
end

-- Only markers on the asked instance (the round's join instance unless a
-- spawn ask names one) answer. A marker on a seam map or a spec twin never
-- does, and no instance yet means no answer at all.
local function on_join(at: TileAddress?, join: MapInstance?): boolean
    return join ~= nil and at ~= nil and at.instance == join
end

type Marker = {
    tile: TileAddress,
    weight: number,
    x: number,
    y: number,
    order: number,
}

-- Seeded draws use absolute X then Y, newest first at matching coordinates.
-- The index supplies birth order even across pages and levels.
local function before(left: Marker, right: Marker): boolean
    if left.x ~= right.x then
        return left.x < right.x
    end
    if left.y ~= right.y then
        return left.y < right.y
    end
    return left.order > right.order
end

-- Select one marker with one draw after summing eligible weights.
local function choose(
    definition: string,
    eligible: (Handle) -> boolean,
    stream: string
): TileAddress?
    local candidates: { Marker } = {}
    local total = 0
    local join = sim.join_instance()
    local markers = sim.query.things({
        filter = { prototype = definition, placement = "placed" },
        order = "oldest",
    })
    if markers.cut_short then
        return nil
    end
    for index, marker in markers.rows do
        local marker_weight = weight(marker)
        if marker_weight > 0 then
            local at = marker.tile
            if at ~= nil and on_join(at, join) and eligible(marker) then
                total += marker_weight
                candidates[#candidates + 1] = {
                    tile = at,
                    weight = marker_weight,
                    x = at.absolute_x,
                    y = at.absolute_y,
                    order = index,
                }
            end
        end
    end
    if total <= 0 then
        return nil
    end

    table.sort(candidates, before)
    local pick = sim.random(stream) * total
    for _, candidate in candidates do
        if pick < candidate.weight then
            return candidate.tile
        end
        pick -= candidate.weight
    end
    return candidates[#candidates].tile
end

-- Empty spawn answers by player key, for playtest notices.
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
local used: { [string]: number } = {}
local cohort_ground: { places: { TileAddress }, next_index: number }? = nil

function map_markers.on_round_bootstrap(): ()
    table.clear(used)
    fallback_spawn.reset()
    cohort_ground = nil
    table.clear(refused)
    arrivals.reset_cohort()
end

function map_markers.reset_round_start_used(): ()
    table.clear(used)
    cohort_ground = nil
    arrivals.reset_cohort()
end

function map_markers.on_round_end(): ()
    table.clear(used)
    fallback_spawn.reset()
    cohort_ground = nil
    table.clear(refused)
    arrivals.reset_cohort()
end

-- A private playtest instance can identify tiles but cannot scope an index
-- query. Page by prototype there and compare each marker's own instance.
local function player_spawns(instance: MapInstance?, cursor: QueryCursor?): ThingPage
    if cursor then
        return sim.query.things({ after = cursor, limit = PLAYER_MARKER_PAGE })
    end
    return sim.query.things({
        shape = if instance and instance.alive then { instance = instance } else { world = true },
        filter = { prototype = "player_spawn", placement = "placed" },
        order = "oldest",
        limit = PLAYER_MARKER_PAGE,
    })
end

local function walkable(at: TileAddress): boolean
    local state = sim.tile_state(at)
    return state ~= nil and state.walkable
end

type Placement = "ground" | "shuttle"

-- Board visibility survives temporary obstructions. At allocation only
-- riders skip the walkability check, since they board a reserved seat.
-- Nil means a marker or fitted-host survey was interrupted.
function map_markers.available_roles(
    join: MapInstance?,
    role: string?,
    placement: Placement?
): ({ [string]: boolean }?, TileAddress?)
    if join == nil then
        return {}, nil
    end
    local openings = spawn_rules.openings()
    local tiles: { [string]: TileAddress } = {}
    local cursor: QueryCursor? = nil
    repeat
        local page = player_spawns(join, cursor)
        if page.cut_short then
            -- An unseen second host could make an apparent match ambiguous.
            return nil, nil
        end
        for _, marker in page.rows do
            if weight(marker) <= 0 or sim.field.get(marker, ARRIVALS_FIELD) == true then
                continue
            end
            local at = marker.tile
            if at == nil or at.instance ~= join then
                continue
            end
            local jobs = marker_jobs(marker, role or "crew")
            if jobs == nil then
                continue
            end
            local key = tile_key.of(at)
            local fallback = sim.field.get(marker, FALLBACK_FIELD) == true
            local human_point = placement ~= "ground" or walkable(at)
            spawn_rules.offer(openings, jobs, fallback, key, human_point)
            local marked = openings.ai_markers
            if marked and marked[key] and not tiles[key] then
                local boxes = hosts.fitted_at(at)
                if boxes == nil then
                    -- An unresolved site could have a second fitted host.
                    return nil, nil
                end
                tiles[key] = at
                for _ in boxes do
                    spawn_rules.host(openings, key)
                end
            end
        end
        cursor = page.next_cursor
    until cursor == nil
    local selected = spawn_rules.ai_host(openings)
    -- Resolve every marked host before checking access. A wall cannot
    -- turn an ambiguous pair into one valid host.
    if selected == nil or (placement and not walkable(tiles[selected])) then
        return openings.available, nil
    end
    openings.available.ai = true
    return openings.available, tiles[selected]
end

type Candidate = Marker & { occupied: boolean }

-- Each draw consumes a private list. Compact its best tier into
-- the prefix already visited, preserving the draw order and weights.
local function draw(candidates: { Candidate }, stream: string): TileAddress?
    if #candidates > 1 then
        table.sort(candidates, before)
    end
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
    used[tile_key.of(chosen)] = sim.tick()
    return chosen
end

-- Only a late joiner can board a ship currently on a different map. Nil
-- means an incomplete scan, which cannot authorize a fallback placement.
local function human_candidates(
    job: string?,
    role: string,
    join: MapInstance?,
    deck: arrivals.OnDeck?,
    first_only: boolean?
): ({ Candidate }?, TileAddress?)
    local best: { Candidate } = {}
    local nearby: TileAddress? = nil
    local best_score = -1
    local cursor: QueryCursor? = nil
    repeat
        local page = player_spawns(if deck then nil else join, cursor)
        if page.cut_short then
            return nil, nil
        end
        for _, marker in page.rows do
            local marker_weight = weight(marker)
            if marker_weight <= 0 then
                continue
            end
            local at = marker.tile
            if at == nil then
                continue
            end
            local arriving = sim.field.get(marker, ARRIVALS_FIELD) == true
            local answers = if arriving then deck ~= nil and deck(at) else on_join(at, join)
            if answers == nil then
                return nil, nil
            elseif not answers then
                continue
            end
            if not nearby and not arriving then
                nearby = at
            end
            local jobs = marker_jobs(marker, role)
            if jobs == nil then
                continue
            end
            local rank = spawn_rules.rank(jobs, job, sim.field.get(marker, FALLBACK_FIELD) == true)
            if rank == nil then
                continue
            end
            local score = rank + (if arriving then 4 else 0)
            if score < best_score then
                continue
            end
            local state = sim.tile_state(at)
            if state == nil or not state.walkable then
                continue
            end
            local occupied = state.body_occupied
            if arriving and (occupied or not breathing.is_fit(sim.matter_read(at.matter))) then
                continue
            end
            if score > best_score then
                best_score = score
                table.clear(best)
            end
            best[#best + 1] = {
                tile = at,
                weight = marker_weight,
                occupied = occupied,
                x = at.absolute_x,
                y = at.absolute_y,
                order = #best + 1,
            }
            if first_only then
                return best, nearby
            end
        end
        cursor = page.next_cursor
    until cursor == nil
    return best, nearby
end

-- An unplaceable assignment would refuse the entire prepared cohort.
-- Reserve distinct safe tiles before allocating any markerless fallback.
function map_markers.reserve_fallback(join: MapInstance, count: number): number?
    local authored, nearby = human_candidates(roles.fallback, "crew", join, nil, true)
    if authored == nil then
        return nil
    end
    if #authored > 0 then
        return count
    end
    local anchor = nearby or join:tile(0, 0)
    local places = if anchor then fallback_spawn.find(anchor, count, used) else {}
    if not places then
        return nil
    end
    cohort_ground = { places = places, next_index = 1 }
    return #places
end

local function claim_host(host: TileAddress?): TileAddress?
    if host then
        used[tile_key.of(host)] = sim.tick()
    end
    return host
end

local function pick_human_spawn(
    job: string?,
    default_role: string,
    join: MapInstance?,
    deck: arrivals.OnDeck?,
    posted: TileAddress?,
    poster: string?
): (TileAddress?, boolean)
    local candidates, nearby = human_candidates(job, default_role, join, deck)
    if candidates == nil then
        return nil, false
    end
    local chosen = draw(candidates, "map_markers.player_spawn")
    if chosen or not join or job ~= roles.fallback or roles.fallback == "" then
        return chosen, true
    end
    -- The posted address also works on private instances, where
    -- MapInstance:tile is unavailable.
    local anchor = nearby or posted or join:tile(0, 0)
    if anchor then
        local places = fallback_spawn.find(anchor, 1, used, poster)
        if not places then
            return nil, false
        end
        chosen = places[1]
        if chosen then
            used[tile_key.of(chosen)] = sim.tick()
        end
    end
    return chosen, true
end

-- Reserve a seat only for the prepared cohort. A full ship refuses boarding.
-- Maps without that service and playtest handoffs use their own markers.
function map_markers.player_spawn(
    ev: RoundSpawnPayload,
    default_role: string,
    cohort: boolean?
): { at: TileAddress? }
    local join = if ev.map ~= nil then ev.map.instance else sim.join_instance()
    local chosen: TileAddress? = nil
    local has_ship = false
    if cohort and ev.map == nil and ev.tag ~= "ai" then
        chosen, has_ship = arrivals.cohort_seat(join, ev.mind)
    end
    local reserved = cohort_ground
    if ev.tag == "ai" then
        local _, host = map_markers.available_roles(join, default_role)
        chosen = claim_host(host)
    elseif not has_ship and cohort and ev.map == nil and reserved and ev.tag == roles.fallback then
        chosen = reserved.places[reserved.next_index]
        reserved.next_index += 1
    elseif not has_ship then
        local player = if ev.map and ev.mind then ev.mind.player else nil
        chosen = pick_human_spawn(ev.tag, default_role, join, nil, ev.map, if player then player.key else nil)
    end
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

-- Revalidate the live offer before boarding. Return it for the board's
-- refusal reply, or nil when any part of the survey is unresolved.
function map_markers.late_player_spawn(job: string, default_role: string): (TileAddress?, { [string]: boolean }?)
    local join = sim.join_instance()
    local available, host = map_markers.available_roles(join, default_role)
    if not available or not available[job] then
        return nil, available
    end
    if job == "ai" then
        return claim_host(host), available
    end
    local deck, surveyed = arrivals.deck(join, shift.service_pending("arrivals"))
    if not surveyed then
        return nil, nil
    end
    local at, complete = pick_human_spawn(job, default_role, join, deck, nil)
    return at, if complete then available else nil
end

-- A status probe must not draw from the spawn stream or reserve a tile.
function map_markers.can_respawn(default_role: string): boolean
    local candidates = human_candidates(nil, default_role, sim.join_instance(), nil, true)
    return candidates ~= nil and #candidates > 0
end

-- Where somebody who died on the way starts over: on the join map, on foot.
function map_markers.respawn_place(default_role: string): TileAddress?
    local at = pick_human_spawn(nil, default_role, sim.join_instance(), nil, nil)
    return at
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
function map_markers.validate_map(ev: MapValidatePayload): {
    diagnostics: { MapValidationDiagnostic },
    playtest_roles: { PlaytestRole },
}
    local function message(key: string): Message
        return sim.msg(key, {})
    end
    local options = map_rules.playtest_roles(ev)
    local rows = map_rules.fallback_spawn_rows(ev, message, options) or table.clone(ev.diagnostics)
    for _, row in map_rules.berth_rows(ev, message) do
        rows[#rows + 1] = row
    end
    return { diagnostics = rows, playtest_roles = options }
end

return map_markers
