-- High-voltage chaining lightning arc discharge with prioritized target
-- selection: arc-attractors, shockable mobs, then station metal structures and
-- turf components. Ports tgstation code/modules/power/tesla/energy_ball.dm:204-368.
local electrocution = require("@lib/electrocution")
local tile_key = require("@lib/tile_key")

local tesla_arc = {}

export type AttractorHandler = {
    eligible: (entity: Handle) -> boolean,
    hit: (entity: Handle, power_j: number, at: TileAddress) -> number,
}

export type ZapOpts = {
    source: Handle?,
    origin: TileAddress,
    power_j: number,
    range: number?,
    cutoff_j: number?,
    max_hops: number?,
    mob_damage: boolean?,
    mob_stun: boolean?,
    metal_damage: boolean?,
    allow_forks: boolean?,
}

export type ZapResult = {
    hops: number,
    targets_hit: number,
    attracted: number,
    mobs_hit: number,
    metal_hit: number,
    grounded_j: number,
}

type TileOffset = {
    read dx: number,
    read dy: number,
    read dist2: number,
}

type ZapBranch = {
    from_tile: TileAddress,
    from_entity: Handle?,
    power_j: number,
    range: number,
}

type TargetChoice = {
    tier: "attractor" | "mob" | "metal_entity" | "metal_turf",
    tile: TileAddress,
    entity: Handle?,
    attractor_handler: AttractorHandler?,
    component_instance: number?,
    key: string,
}

type ScoredChoice = {
    choice: TargetChoice,
    dist2: number,
    ay: number,
    ax: number,
}

tesla_arc.TAG_ATTRACTOR = "lunatic/tfs:arc_attractor"

local SILICON_TAG = "lunatic/tfs:silicon"
-- Declared `EngineRow::Gas` / `DoorChannel::Air` crossing (`content/compositions.luau`).
local ARC_CROSSING = "gas"

local DEFAULT_RANGE = 7
local MAX_RANGE = 16
local MAX_TURF_SCAN_RANGE = 7
local DEFAULT_CUTOFF_J = 100_000.0
local DEFAULT_MAX_HOPS = 8
local MAX_HOPS_CAP = 32
local FORK_CHANCE = 0.2
local RANDOM_STREAM = "tesla_arc"

local ATTRACTOR_CHAIN_RANGE = 5
local MOB_CHAIN_RANGE = 5
local SILICON_CHAIN_RANGE = 7
local METAL_CHAIN_RANGE = 3
local MOB_STUN_SECONDS = 4.0
local TURF_SCAN_HEADROOM = 0.08
local HOP_HEADROOM = 0.12

local MIN_ARC_SEG_DIST = 0.5
local MAX_ARC_SEG_DIST = 8.0
local SHORT_ARC_CUTOFF = 2.25
local MID_ARC_CUTOFF = 4.75
local SHORT_BASE_RANGE = 1.5
local MID_BASE_RANGE = 3.5
local LONG_BASE_RANGE = 6.5

local FX_ARC_SHORT = "lunatic/tfs:tesla_arc_short"
local FX_ARC_MID = "lunatic/tfs:tesla_arc_mid"
local FX_ARC_LONG = "lunatic/tfs:tesla_arc_long"
local FX_HIT = "lunatic/tfs:tesla_hit"

local SOUND_BOLT = "tesla_bolt"
local SOUND_SHOCK = "tesla_shock"
local SPARK_SOUNDS: { string } = table.freeze({
    "tesla_spark_1",
    "tesla_spark_2",
    "tesla_spark_3",
    "tesla_spark_4",
})

local METAL_DAMAGE_DIVISOR = 150_000.0
local METAL_DAMAGE_MIN = 4.0
local METAL_DAMAGE_MAX = 30.0

-- Metal structures declaring `structural_response` in `content/structures/`.
-- Only these prototypes may be passed to `sim.structural.expose`.
local structural_protos: { [string]: boolean } = {
    airlock = true,
    airlock_wide = true,
    shuttle_hatch = true,
    blast_door = true,
    shutters = true,
    firelock = true,
    firelock_edge = true,
    girder = true,
    reinforced_girder = true,
    wall_frame = true,
    reinforced_wall_frame = true,
    grille_unbolted = true,
    machine_frame = true,
    stationary_tank_frame = true,
    roof_parapet = true,
    grav_smes = true,
}
local STRUCTURAL_PROTOS = table.freeze(structural_protos)

-- Non-metal, glass, natural, marker, sign, or tier-1 prototypes excluded from
-- tier-3 metal targeting (mirrors tg energy_ball.dm:223-239 exclusions).
local non_metal_protos: { [string]: boolean } = {
    grounding_rod = true,
    window = true,
    window_reinforced = true,
    window_lead = true,
    window_reinforced_lead = true,
    windoor = true,
    windoor_secure = true,
    windoor_assembly = true,
    windoor_assembly_anchored = true,
    window_pane_unsealed = true,
    lead_window_pane_unsealed = true,
    reinforced_window_frame = true,
    reinforced_lead_window_frame = true,
    wood_table = true,
    felt_table = true,
    diner_booth = true,
    outcrop = true,
    player_spawn = true,
    threat_spawn = true,
    hazard_diamond = true,
    security_camera = true,
}
local NON_METAL_PROTOS = table.freeze(non_metal_protos)

-- Metal turf wall components (tier 3b, all declare `structural_response`).
local WALL_COMPONENTS: { string } = table.freeze({
    "reinforced_wall",
    "titanium_wall",
    "wall",
    "grille",
})

-- Metal turf floor components (tier 3c, all declare `structural_response`).
local FLOOR_COMPONENTS: { string } = table.freeze({
    "hull_plate",
    "reinforcement",
    "floor_tiles",
    "floor_tiles_large",
    "floor_tiles_half_h",
    "floor_tiles_half_v",
    "floor_tiles_edge_s",
    "floor_tiles_edge_n",
    "floor_tiles_edge_e",
    "floor_tiles_edge_w",
    "floor_tiles_corner_se",
    "floor_tiles_corner_nw",
    "floor_tiles_corner_ne",
    "floor_tiles_corner_sw",
    "textured_floor",
    "textured_floor_large",
    "textured_floor_half_h",
    "textured_floor_half_v",
    "textured_floor_edge_s",
    "textured_floor_edge_n",
    "textured_floor_edge_e",
    "textured_floor_edge_w",
    "textured_floor_corner_se",
    "textured_floor_corner_nw",
    "textured_floor_corner_ne",
    "textured_floor_corner_sw",
    "nonslip_floor",
    "titanium_blue",
    "titanium_white",
    "catwalk_floor_iron",
    "catwalk_floor_iron_open",
    "catwalk_floor_smooth_iron",
    "catwalk_floor_smooth_iron_open",
    "catwalk_floor_maintenance",
    "catwalk_floor_maintenance_open",
    "catwalk_floor_titanium",
    "catwalk_floor_titanium_open",
    "catwalk",
    "station_base",
    "lattice",
})

-- Deterministic distance-sorted tile offsets for bounded turf scanning.
local TURF_OFFSETS: { TileOffset } = (function(): { TileOffset }
    local list: { TileOffset } = {}
    local max_r2 = MAX_TURF_SCAN_RANGE * MAX_TURF_SCAN_RANGE
    for dy = -MAX_TURF_SCAN_RANGE, MAX_TURF_SCAN_RANGE do
        for dx = -MAX_TURF_SCAN_RANGE, MAX_TURF_SCAN_RANGE do
            local dist2 = dx * dx + dy * dy
            if dist2 > 0 and dist2 <= max_r2 then
                list[#list + 1] = table.freeze({ dx = dx, dy = dy, dist2 = dist2 })
            end
        end
    end
    table.sort(list, function(a: TileOffset, b: TileOffset): boolean
        if a.dist2 ~= b.dist2 then
            return a.dist2 < b.dist2
        end
        if a.dy ~= b.dy then
            return a.dy < b.dy
        end
        return a.dx < b.dx
    end)
    return table.freeze(list)
end)()

local defined = false
-- Loaded prototype-id -> attractor handler registry (persists across rounds).
local attractors: { [string]: AttractorHandler } = {}

local function entity_key(entity: Handle): string
    return tostring(entity)
end

local function is_finite(value: number): boolean
    return value == value and value < math.huge and value > -math.huge
end

local function clamp_int(value: number, lo: number, hi: number): number
    if value ~= value then
        return lo
    end
    local whole = value // 1
    if whole < lo then
        return lo
    end
    if whole > hi then
        return hi
    end
    return whole
end

local function attractor_handler_for(entity: Handle): AttractorHandler?
    local proto = entity.prototype
    if proto ~= nil and attractors[proto] ~= nil then
        return attractors[proto]
    end
    local base = entity.base
    if base ~= nil and attractors[base] ~= nil then
        return attractors[base]
    end
    return nil
end

local function is_metal_entity(entity: Handle): boolean
    local proto = entity.prototype
    if proto ~= nil and NON_METAL_PROTOS[proto] == true then
        return false
    end
    local base = entity.base
    if base ~= nil and NON_METAL_PROTOS[base] == true then
        return false
    end
    return true
end

local function is_structural_proto(entity: Handle): boolean
    local proto = entity.prototype
    if proto ~= nil and STRUCTURAL_PROTOS[proto] == true then
        return true
    end
    local base = entity.base
    return base ~= nil and STRUCTURAL_PROTOS[base] == true
end

local function emit_arc_segment(
    from_tile: TileAddress,
    dx: number,
    dy: number,
    dist: number
): ()
    local seg_dist = dist
    local dir_x = dx
    local dir_y = dy
    if seg_dist < MIN_ARC_SEG_DIST then
        seg_dist = MIN_ARC_SEG_DIST
        if dir_x == 0 and dir_y == 0 then
            dir_x = 1
        end
    elseif seg_dist > MAX_ARC_SEG_DIST then
        seg_dist = MAX_ARC_SEG_DIST
    end
    local effect = FX_ARC_LONG
    local base_range = LONG_BASE_RANGE
    if seg_dist <= SHORT_ARC_CUTOFF then
        effect = FX_ARC_SHORT
        base_range = SHORT_BASE_RANGE
    elseif seg_dist <= MID_ARC_CUTOFF then
        effect = FX_ARC_MID
        base_range = MID_BASE_RANGE
    end
    local scale = math.clamp(
        seg_dist / base_range,
        MIN_ARC_SEG_DIST / base_range,
        MAX_ARC_SEG_DIST / base_range
    )
    sim.visual.emit({
        effect = effect,
        at = from_tile,
        direction_x = dir_x,
        direction_y = dir_y,
        scale = scale,
    })
end

local function emit_arc_visual(from_tile: TileAddress, to_tile: TileAddress): ()
    local from_ax = from_tile.absolute_x
    local from_ay = from_tile.absolute_y
    local to_ax = to_tile.absolute_x
    local to_ay = to_tile.absolute_y
    local dx = to_ax - from_ax
    local dy = to_ay - from_ay
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= MAX_ARC_SEG_DIST then
        emit_arc_segment(from_tile, dx, dy, dist)
        return
    end
    -- Split long hops (> 8 tiles) into two clamped segments.
    local mid_tile = sim.map_tile(
        from_tile,
        from_tile.x + (dx // 2),
        from_tile.y + (dy // 2),
        from_tile.z
    )
    if mid_tile == nil then
        emit_arc_segment(from_tile, dx, dy, MAX_ARC_SEG_DIST)
        return
    end
    local mid_ax = mid_tile.absolute_x
    local mid_ay = mid_tile.absolute_y
    local dx1 = mid_ax - from_ax
    local dy1 = mid_ay - from_ay
    emit_arc_segment(from_tile, dx1, dy1, math.sqrt(dx1 * dx1 + dy1 * dy1))
    local dx2 = to_ax - mid_ax
    local dy2 = to_ay - mid_ay
    emit_arc_segment(mid_tile, dx2, dy2, math.sqrt(dx2 * dx2 + dy2 * dy2))
end

local function find_turf_target(
    at: TileAddress,
    hop_range: number,
    shocked_tiles: { [string]: boolean }
): TargetChoice?
    local scan_r = if hop_range > MAX_TURF_SCAN_RANGE then MAX_TURF_SCAN_RANGE else hop_range
    local max_r2 = scan_r * scan_r
    local at_x = at.x
    local at_y = at.y
    local at_z = at.z
    local inst_prefix = string.match(tile_key.of(at), "^%d+:") or ""
    local best_floor: TargetChoice? = nil

    for i = 1, #TURF_OFFSETS do
        if sim.headroom() < TURF_SCAN_HEADROOM then
            break
        end
        local off = TURF_OFFSETS[i]
        if off.dist2 > max_r2 then
            break
        end
        local nx = at_x + off.dx
        local ny = at_y + off.dy
        local key = inst_prefix .. nx .. ":" .. ny .. ":" .. at_z
        if not shocked_tiles[key] then
            local tile = sim.map_tile(at, nx, ny, at_z)
            if tile ~= nil then
                local wall_inst: number? = nil
                for w = 1, #WALL_COMPONENTS do
                    local inst = sim.component_instance(tile, WALL_COMPONENTS[w])
                    if inst ~= nil then
                        wall_inst = inst
                        break
                    end
                end
                if wall_inst ~= nil then
                    if sim.query.crossing(at, tile, ARC_CROSSING) then
                        return {
                            tier = "metal_turf",
                            tile = tile,
                            entity = nil,
                            attractor_handler = nil,
                            component_instance = wall_inst,
                            key = key,
                        }
                    end
                elseif best_floor == nil then
                    local floor_inst: number? = nil
                    for f = 1, #FLOOR_COMPONENTS do
                        local inst = sim.component_instance(tile, FLOOR_COMPONENTS[f])
                        if inst ~= nil then
                            floor_inst = inst
                            break
                        end
                    end
                    if floor_inst ~= nil and sim.query.crossing(at, tile, ARC_CROSSING) then
                        local choice: TargetChoice = {
                            tier = "metal_turf",
                            tile = tile,
                            entity = nil,
                            attractor_handler = nil,
                            component_instance = floor_inst,
                            key = key,
                        }
                        best_floor = choice
                    end
                end
            end
        end
    end
    return best_floor
end

local function is_closer(
    dist2: number,
    ay: number,
    ax: number,
    key: string,
    best: ScoredChoice
): boolean
    if dist2 ~= best.dist2 then
        return dist2 < best.dist2
    end
    if ay ~= best.ay then
        return ay < best.ay
    end
    if ax ~= best.ax then
        return ax < best.ax
    end
    return key < best.choice.key
end

-- A missing tier could hide a better target. Stop this branch if the
-- search runs out of fuel before the tier is ranked.
local function hop_candidates(at: TileAddress, hop_range: number, kind: EntityKind): { Handle }?
    local page = sim.query.things({
        center = at,
        shape = { circle = { radius = hop_range } },
        filter = { kind = kind, placement = "placed" },
        order = "distance",
    })
    return if page.cut_short or page.next_cursor ~= nil then nil else page.rows
end

local function scan_fixtures(
    at: TileAddress,
    at_instance: MapInstance,
    at_ax: number,
    at_ay: number,
    nearby: { Handle },
    source: Handle?,
    from_entity: Handle?,
    shocked_entities: { [string]: boolean },
    best_attractor: ScoredChoice?,
    best_metal: ScoredChoice?
): (ScoredChoice?, ScoredChoice?)
    for _, entity in nearby do
        if
            entity.alive
            and (source == nil or entity ~= source)
            and (from_entity == nil or entity ~= from_entity)
        then
            local target_tile = entity.tile
            if target_tile ~= nil and target_tile.instance == at_instance then
                local tx = target_tile.absolute_x
                local ty = target_tile.absolute_y
                local dx = tx - at_ax
                local dy = ty - at_ay
                local dist2 = dx * dx + dy * dy
                if best_attractor ~= nil and dist2 > best_attractor.dist2 then
                    break
                end
                local ekey = entity_key(entity)
                if not shocked_entities[ekey] then
                    if sim.tag.has({ entity = entity, tag = tesla_arc.TAG_ATTRACTOR }) then
                        if
                            best_attractor == nil
                            or is_closer(dist2, ty, tx, ekey, best_attractor)
                        then
                            local handler = attractor_handler_for(entity)
                            local eligible = if handler ~= nil
                                then handler.eligible(entity)
                                else true
                            if eligible and sim.query.crossing(at, target_tile, ARC_CROSSING) then
                                local choice: TargetChoice = {
                                    tier = "attractor",
                                    tile = target_tile,
                                    entity = entity,
                                    attractor_handler = handler,
                                    component_instance = nil,
                                    key = ekey,
                                }
                                best_attractor = {
                                    choice = choice,
                                    dist2 = dist2,
                                    ay = ty,
                                    ax = tx,
                                }
                            end
                        end
                    elseif best_attractor == nil then
                        if best_metal == nil or is_closer(dist2, ty, tx, ekey, best_metal) then
                            if
                                is_metal_entity(entity)
                                and sim.query.crossing(at, target_tile, ARC_CROSSING)
                            then
                                local choice: TargetChoice = {
                                    tier = "metal_entity",
                                    tile = target_tile,
                                    entity = entity,
                                    attractor_handler = nil,
                                    component_instance = nil,
                                    key = ekey,
                                }
                                best_metal = {
                                    choice = choice,
                                    dist2 = dist2,
                                    ay = ty,
                                    ax = tx,
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    return best_attractor, best_metal
end

local function pick_target(
    at: TileAddress,
    hop_range: number,
    source: Handle?,
    from_entity: Handle?,
    shocked_entities: { [string]: boolean },
    shocked_tiles: { [string]: boolean }
): TargetChoice?
    local at_instance = at.instance
    local at_ax = at.absolute_x
    local at_ay = at.absolute_y

    local structures = hop_candidates(at, hop_range, "structure")
    if structures == nil then
        return nil
    end
    local best_attractor, best_metal = scan_fixtures(
        at,
        at_instance,
        at_ax,
        at_ay,
        structures,
        source,
        from_entity,
        shocked_entities,
        nil,
        nil
    )
    local machines = hop_candidates(at, hop_range, "machine")
    if machines == nil then
        return nil
    end
    best_attractor, best_metal = scan_fixtures(
        at,
        at_instance,
        at_ax,
        at_ay,
        machines,
        source,
        from_entity,
        shocked_entities,
        best_attractor,
        best_metal
    )
    if best_attractor ~= nil then
        return best_attractor.choice
    end

    local bodies = hop_candidates(at, hop_range, "body")
    if bodies == nil then
        return nil
    end
    -- Equal-distance bodies rank by column, then row. Keep the first
    -- eligible body on the winning tile (newest birth first).
    local mob: TargetChoice? = nil
    local best_dist2, best_x, best_y = math.huge, math.huge, math.huge
    for _, entity in bodies do
        if not entity.alive or entity == source or entity == from_entity then
            continue
        end
        local target_tile = entity.tile
        if target_tile == nil or target_tile.instance ~= at_instance then
            continue
        end
        local x, y = target_tile.absolute_x, target_tile.absolute_y
        local dx, dy = x - at_ax, y - at_ay
        local dist2 = dx * dx + dy * dy
        if dist2 > best_dist2 then
            break
        elseif dist2 == best_dist2 and (x > best_x or (x == best_x and y >= best_y)) then
            continue
        end
        local ekey = entity_key(entity)
        if
            not shocked_entities[ekey]
            and electrocution.is_shockable_mob(entity)
            and not sim.tag.has({ entity = entity, tag = electrocution.TAG_TESLA_IMMUNE })
            and sim.query.crossing(at, target_tile, ARC_CROSSING)
        then
            best_dist2, best_x, best_y = dist2, x, y
            local choice: TargetChoice = {
                tier = "mob",
                tile = target_tile,
                entity = entity,
                attractor_handler = nil,
                component_instance = nil,
                key = ekey,
            }
            mob = choice
        end
    end

    if mob ~= nil then
        return mob
    elseif best_metal ~= nil then
        return best_metal.choice
    end
    return find_turf_target(at, hop_range, shocked_tiles)
end

local function compute_metal_damage(power_j: number): number
    local dmg = power_j / METAL_DAMAGE_DIVISOR
    if dmg < METAL_DAMAGE_MIN then
        return METAL_DAMAGE_MIN
    end
    if dmg > METAL_DAMAGE_MAX then
        return METAL_DAMAGE_MAX
    end
    return dmg
end

function tesla_arc.define(): ()
    if defined then
        return
    end
    defined = true
    sim.define("tag", tesla_arc.TAG_ATTRACTOR, {})
end

function tesla_arc.reset(): ()
    -- No transient round-local state is retained across ticks; the prototype
    -- attractor registry stays loaded across rounds.
end

function tesla_arc.register_attractor(proto_id: string, handler: AttractorHandler): ()
    attractors[proto_id] = handler
end

-- Discharge a high-voltage arc chain from `opts.origin` and return tally counts.
function tesla_arc.zap(opts: ZapOpts): ZapResult
    local result: ZapResult = {
        hops = 0,
        targets_hit = 0,
        attracted = 0,
        mobs_hit = 0,
        metal_hit = 0,
        grounded_j = 0.0,
    }
    if not is_finite(opts.power_j) or opts.power_j <= 0.0 then
        return result
    end
    local cutoff_j = if opts.cutoff_j ~= nil then opts.cutoff_j else DEFAULT_CUTOFF_J
    if not is_finite(cutoff_j) then
        return result
    end
    local max_hops = if opts.max_hops ~= nil
        then clamp_int(opts.max_hops, 0, MAX_HOPS_CAP)
        else DEFAULT_MAX_HOPS
    if opts.power_j < cutoff_j or max_hops <= 0 then
        return result
    end
    local initial_range = if opts.range ~= nil
        then clamp_int(opts.range, 1, MAX_RANGE)
        else DEFAULT_RANGE
    local mob_damage = opts.mob_damage ~= false
    local mob_stun = opts.mob_stun ~= false
    local metal_damage = opts.metal_damage ~= false
    local allow_forks = opts.allow_forks ~= false

    local shocked_entities: { [string]: boolean } = {}
    local shocked_tiles: { [string]: boolean } = {}
    if opts.source ~= nil and opts.source.alive then
        shocked_entities[entity_key(opts.source)] = true
    end

    local queue: { ZapBranch } = {
        {
            from_tile = opts.origin,
            from_entity = opts.source,
            power_j = opts.power_j,
            range = initial_range,
        },
    }
    local head = 1
    local queue_cap = max_hops * 2

    while head <= #queue and result.hops < max_hops do
        if sim.headroom() < HOP_HEADROOM then
            break
        end
        local branch = queue[head]
        head += 1
        if branch.power_j >= cutoff_j then
            local choice = pick_target(
                branch.from_tile,
                branch.range,
                opts.source,
                branch.from_entity,
                shocked_entities,
                shocked_tiles
            )
            if choice ~= nil then
                local to_tile = choice.tile
                result.hops += 1
                result.targets_hit += 1
                emit_arc_visual(branch.from_tile, to_tile)
                if result.hops == 1 then
                    sim.sound.play({ sound = SOUND_BOLT, at = branch.from_tile })
                end

                local next_power_j = 0.0
                local next_range = METAL_CHAIN_RANGE
                local next_entity: Handle? = choice.entity
                local stop_branch = false

                if choice.tier == "attractor" then
                    shocked_entities[choice.key] = true
                    result.attracted += 1
                    local target = choice.entity
                    local handler = choice.attractor_handler
                    local remaining_j = 0.0
                    if target ~= nil and handler ~= nil then
                        remaining_j = handler.hit(target, branch.power_j, to_tile)
                    else
                        sim.visual.emit({ effect = FX_HIT, at = to_tile })
                    end
                    if remaining_j <= 0.0 then
                        result.grounded_j += branch.power_j
                        stop_branch = true
                    else
                        if remaining_j < branch.power_j then
                            result.grounded_j += (branch.power_j - remaining_j)
                        end
                        next_power_j = remaining_j
                        next_range = ATTRACTOR_CHAIN_RANGE
                    end
                elseif choice.tier == "mob" then
                    shocked_entities[choice.key] = true
                    result.mobs_hit += 1
                    sim.visual.emit({ effect = FX_HIT, at = to_tile })
                    local target = choice.entity
                    if target ~= nil then
                        if mob_damage or mob_stun then
                            local damage = 0.0
                            if mob_damage then
                                local base_dmg = ((branch.power_j / 600.0) + 0.5) // 1
                                if base_dmg > 90 then
                                    base_dmg = 90
                                end
                                local jitter = ((sim.random(RANDOM_STREAM) * 11) // 1) - 5
                                damage = base_dmg + jitter
                                if damage < 0 then
                                    damage = 0
                                end
                            end
                            electrocution.shock(target, {
                                damage = damage,
                                source = branch.from_entity or opts.source,
                                stun_seconds = if not mob_damage and mob_stun
                                    then MOB_STUN_SECONDS
                                    else nil,
                                tesla = true,
                                no_stun = not mob_stun,
                                sound = false,
                            })
                        end
                        local is_silicon = sim.tag.has({ entity = target, tag = SILICON_TAG })
                        next_range = if is_silicon then SILICON_CHAIN_RANGE else MOB_CHAIN_RANGE
                    else
                        next_range = MOB_CHAIN_RANGE
                    end
                    sim.sound.play({ sound = SOUND_SHOCK, at = to_tile })
                    next_power_j = branch.power_j / 1.5
                elseif choice.tier == "metal_entity" then
                    shocked_entities[choice.key] = true
                    result.metal_hit += 1
                    sim.visual.emit({ effect = FX_HIT, at = to_tile })
                    local spark_idx = ((sim.random(RANDOM_STREAM) * #SPARK_SOUNDS) // 1) + 1
                    sim.sound.play({ sound = SPARK_SOUNDS[spark_idx], at = to_tile })
                    local target = choice.entity
                    if metal_damage and target ~= nil and is_structural_proto(target) then
                        local dmg = compute_metal_damage(branch.power_j)
                        sim.structural.expose({ target = target, impact = dmg })
                    end
                    next_power_j = branch.power_j * 0.5
                    next_range = METAL_CHAIN_RANGE
                else
                    shocked_tiles[choice.key] = true
                    result.metal_hit += 1
                    sim.visual.emit({ effect = FX_HIT, at = to_tile })
                    local spark_idx = ((sim.random(RANDOM_STREAM) * #SPARK_SOUNDS) // 1) + 1
                    sim.sound.play({ sound = SPARK_SOUNDS[spark_idx], at = to_tile })
                    local inst = choice.component_instance
                    if metal_damage and inst ~= nil then
                        local dmg = compute_metal_damage(branch.power_j)
                        sim.structural.expose({
                            at = to_tile,
                            component_instance = inst,
                            impact = dmg,
                        })
                    end
                    next_power_j = branch.power_j * 0.5
                    next_range = METAL_CHAIN_RANGE
                end

                if not stop_branch and next_power_j >= cutoff_j and result.hops < max_hops then
                    if
                        allow_forks
                        and (next_power_j * 0.5) >= cutoff_j
                        and sim.random(RANDOM_STREAM) < FORK_CHANCE
                    then
                        local split_j = next_power_j * 0.5
                        if #queue < queue_cap then
                            queue[#queue + 1] = {
                                from_tile = to_tile,
                                from_entity = next_entity,
                                power_j = split_j,
                                range = next_range,
                            }
                        end
                        if #queue < queue_cap then
                            queue[#queue + 1] = {
                                from_tile = to_tile,
                                from_entity = next_entity,
                                power_j = split_j,
                                range = next_range,
                            }
                        end
                    elseif #queue < queue_cap then
                        queue[#queue + 1] = {
                            from_tile = to_tile,
                            from_entity = next_entity,
                            power_j = next_power_j,
                            range = next_range,
                        }
                    end
                end
            end
        end
    end

    return result
end

return table.freeze(tesla_arc)
