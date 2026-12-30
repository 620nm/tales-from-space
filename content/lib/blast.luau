-- Radial blast wave dispatch, body-damage completion, flash choreography,
-- fallout residue, and shrapnel bursts.
--
-- Blasts travel through the engine's `sim.force.radial` 8-connected wave
-- using the pack's `blast` crossings row (`content/compositions.luau`) and
-- per-component/structure `structural_response` absorption and breaking
-- thresholds. `blast.on_radial_done` (registered on `force.radial.done` in
-- `content/main.luau`) pages `sim.query.blast_hits` and applies body damage
-- scaled by hit strength under `MAX_SCRIPT_HIT` (40 per pool).
local bloodshed = require("@lib/bloodshed")
local ignition = require("@lib/ignition")
local residue_kinds = require("@lib/residue_kinds")

local blast = {}

-- A sized blast's three ring radii (`explosion(src, devastation, heavy, light)`),
-- mapped onto the engine blast wave's `radius`, `strength`, and `falloff`.
export type BlastSize = {
    devastation: number,
    heavy: number,
    light: number,
}

-- Options for a direct engine radial wave (`blast.fire`), usable for both
-- destructive blasts and zero-damage inward pull waves (`inward = true`).
export type BlastFireOptions = {
    radius: number,
    strength: number,
    falloff: number?,
    level_cost: number?,
    inward: boolean?,
    cause: string?,
    hold_notice: string?,
    damage_scale: number?,
    extra_tag: string?,
}

-- Engine `MAX_SCRIPT_HIT` ceiling per damage pool per `sim.damage.apply` call.
local MAX_SCRIPT_HIT = 40
local HIT_PAGE_LIMIT = 64
local MAX_HIT_PAGES = 128

-- Damage bands (pack-tuned; tg frag grenade uses explosion radii at
-- syndieminibomb.dm:35-37). Every pool stays <= MAX_SCRIPT_HIT.
local EXTREME: { [string]: number } = { brute = 40, burn = 40 }
local CENTER: { [string]: number } = { brute = 40, burn = 20 }
local MIDDLE: { [string]: number } = { brute = 25, burn = 15 }
local RING: { [string]: number } = { brute = 15, burn = 10 }
table.freeze(EXTREME)
table.freeze(CENTER)
table.freeze(MIDDLE)
table.freeze(RING)

-- A blast reaching a warehouse machine tears it down and releases its local
-- stock. Each store spills independently, even when a conveyor is mid-trip.
local WAREHOUSE: { [string]: boolean } = {
    matter_lockbox = true,
    matter_conveyor = true,
    department_lathe = true,
    recycler = true,
    protolathe = true,
}
table.freeze(WAREHOUSE)

-- Wave strength anchors matching `content/compositions.luau` structural tiers:
-- plain window (10), plain wall -> girder (40), wall obliteration (80),
-- plating hull breach (100), reinforced wall obliteration (160).
local LIGHT_STRENGTH = 10
local HEAVY_STRENGTH = 40
local CENTER_STRENGTH = 80
local DEVASTATE_STRENGTH = 100
local EXTREME_STRENGTH = 160

-- Compact default wave (frag grenade / LOX detonation): reaches origin (25),
-- cardinal neighbors (10, shattering adjacent plain glass), and unobstructed
-- diagonals (3.79), stopping before distance 2 (25 - 30 < 0).
local COMPACT_RADIUS = 2
local COMPACT_STRENGTH = 25
local COMPACT_FALLOFF = 15
local COMPACT_CENTER_FLOOR = 20

local TOKEN_PREFIX = "tfs_blast:"
local RING_BOUNDARY_MARGIN = 1.005
local SHRAPNEL_RADIUS = 10
local GOLDEN_ANGLE = 2.399963229728653
local RING_SHARE = 1
local BLAST_EFFECT = "lunatic/tfs:blast"

local burst_seq = 0

local function encode_token(
    scale: number,
    heavy_floor: number,
    center_floor: number,
    extra_tag: string?
): string
    local base = TOKEN_PREFIX
        .. tostring(scale)
        .. ":"
        .. tostring(heavy_floor)
        .. ":"
        .. tostring(center_floor)
    if extra_tag ~= nil and extra_tag ~= "" then
        return base .. ":" .. extra_tag
    end
    return base
end

local function decode_token(token: unknown): (number?, number?, number?, string?)
    if type(token) ~= "string" then
        return nil, nil, nil, nil
    end
    local s_scale, s_heavy, s_center, extra_tag =
        string.match(token, "^tfs_blast:([^:]+):([^:]+):([^:]+):(.+)$")
    if s_scale == nil then
        s_scale, s_heavy, s_center = string.match(token, "^tfs_blast:([^:]+):([^:]+):([^:]+)$")
    end
    if s_scale == nil or s_heavy == nil or s_center == nil then
        return nil, nil, nil, nil
    end
    local scale = tonumber(s_scale)
    local heavy_floor = tonumber(s_heavy)
    local center_floor = tonumber(s_center)
    if scale == nil or heavy_floor == nil or center_floor == nil or scale < 0 then
        return nil, nil, nil, nil
    end
    return scale, heavy_floor, center_floor, extra_tag
end

-- Extract the optional 4th caller tag from a `force.radial.done` token, or nil.
function blast.token_tag(token: unknown): string?
    local _, _, _, extra_tag = decode_token(token)
    return extra_tag
end

local function clamp_hit(amount: number): number
    if amount <= 0 then
        return 0
    end
    if amount > MAX_SCRIPT_HIT then
        return MAX_SCRIPT_HIT
    end
    return amount
end

local function hit_amounts(
    strength: number,
    distance: number,
    scale: number,
    heavy_floor: number,
    center_floor: number
): { [string]: number }
    if scale == 1 then
        if strength >= EXTREME_STRENGTH then
            return EXTREME
        elseif distance == 0 or strength >= center_floor then
            return CENTER
        elseif strength >= heavy_floor then
            return MIDDLE
        end
        return RING
    end
    local brute: number
    local burn: number
    if strength >= EXTREME_STRENGTH then
        brute, burn = 40, 40
    elseif distance == 0 or strength >= center_floor then
        brute, burn = 40, 20
    elseif strength >= heavy_floor then
        brute, burn = 25, 15
    else
        brute, burn = 15, 10
    end
    local scaled: { [string]: number } = {
        brute = clamp_hit(brute * scale),
        burn = clamp_hit(burn * scale),
    }
    return scaled
end

local function fire_wave(
    at: TileAddress,
    opts: BlastFireOptions,
    heavy_floor: number,
    center_floor: number
): ForceRefusal?
    local inward = opts.inward == true
    local default_scale = if inward then 0 else 1
    local scale = if opts.damage_scale ~= nil then opts.damage_scale else default_scale
    local token: string? = nil
    if scale > 0 then
        bloodshed.note_blast(at)
        token = encode_token(scale, heavy_floor, center_floor, opts.extra_tag)
    elseif opts.extra_tag ~= nil and opts.extra_tag ~= "" then
        token = encode_token(0, heavy_floor, center_floor, opts.extra_tag)
    end
    return sim.force.radial({
        at = at,
        radius = opts.radius,
        strength = opts.strength,
        falloff = opts.falloff,
        level_cost = opts.level_cost,
        inward = inward,
        cause = opts.cause,
        hold_notice = opts.hold_notice,
        token = token,
    })
end

-- Fire one radial wave through `sim.force.radial`. Inward pulls default to
-- `damage_scale = 0`; outward blasts default to `damage_scale = 1`.
function blast.fire(at: TileAddress, opts: BlastFireOptions): ForceRefusal?
    return fire_wave(at, opts, HEAVY_STRENGTH, CENTER_STRENGTH)
end

-- Fire a blast wave sized either as the compact grenade/LOX charge (`size == nil`)
-- or calibrated from `BlastSize` devastation/heavy/light radii.
function blast.apply(
    at: TileAddress,
    size: BlastSize?,
    cause: string?,
    hold_notice: string?,
    extra_tag: string?
): ForceRefusal?
    if size == nil then
        return fire_wave(
            at,
            {
                radius = COMPACT_RADIUS,
                strength = COMPACT_STRENGTH,
                falloff = COMPACT_FALLOFF,
                level_cost = COMPACT_FALLOFF,
                cause = cause,
                hold_notice = hold_notice,
                damage_scale = 1,
                extra_tag = extra_tag,
            },
            COMPACT_CENTER_FLOOR,
            COMPACT_CENTER_FLOOR
        )
    end
    local radius = if size.light >= 1 then math.ceil(size.light) else 1
    local span = radius + 1
    local strength = span * LIGHT_STRENGTH
    if size.heavy > 0 then
        local heavy_r = (size.heavy + 0.5) // 1
        if heavy_r > radius then
            heavy_r = radius
        end
        local heavy_rem = span - heavy_r
        local denom = if heavy_rem > 1 then heavy_rem else 1
        local heavy_s = (HEAVY_STRENGTH * span / denom) * RING_BOUNDARY_MARGIN
        if heavy_s > strength then
            strength = heavy_s
        end
    end
    if size.devastation > 0 then
        local dev_r = (size.devastation + 0.5) // 1
        if dev_r > radius then
            dev_r = radius
        end
        local dev_rem = span - dev_r
        local denom = if dev_rem > 1 then dev_rem else 1
        local dev_s = (DEVASTATE_STRENGTH * span / denom) * RING_BOUNDARY_MARGIN
        if dev_s > strength then
            strength = dev_s
        end
    end
    local falloff = strength / span
    return fire_wave(
        at,
        {
            radius = radius,
            strength = strength,
            falloff = falloff,
            level_cost = falloff,
            cause = cause,
            hold_notice = hold_notice,
            damage_scale = 1,
            extra_tag = extra_tag,
        },
        HEAVY_STRENGTH,
        CENTER_STRENGTH
    )
end

-- `force.radial.done` completion handler wired in `content/main.luau`.
-- Pages `sim.query.blast_hits` within a bounded loop and applies capped body
-- damage only to live bodies reached by the wave.
function blast.on_radial_done(ev: ForceRadialDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local blast_id = ev.blast_id
    if blast_id == nil then
        return
    end
    local scale, heavy_floor, center_floor = decode_token(ev.token)
    if scale == nil or scale <= 0 or heavy_floor == nil or center_floor == nil then
        return
    end
    if ev.origin ~= nil then
        bloodshed.note_blast(ev.origin)
    end
    local cursor: number? = nil
    for _ = 1, MAX_HIT_PAGES do
        local page = sim.query.blast_hits(blast_id, cursor, HIT_PAGE_LIMIT)
        for _, hit in page.hits do
            local target = hit.entity
            if hit.alive and target ~= nil then
                if
                    WAREHOUSE[target.prototype or ""]
                    and (
                        hit.strength >= DEVASTATE_STRENGTH
                        or (
                            hit.distance <= 1.5
                            and (ev.origin == nil or hit.level == ev.origin.z)
                        )
                    )
                then
                    sim.entity.despawn({ entity = target, contents = "release" })
                elseif sim.body.read(target) ~= nil then
                    local amounts = hit_amounts(
                        hit.strength,
                        hit.distance,
                        scale,
                        heavy_floor,
                        center_floor
                    )
                    sim.damage.apply({ target = target, amounts = amounts })
                end
            end
        end
        if page.next_cursor == nil then
            break
        end
        cursor = page.next_cursor
    end
end

local function round_sym(v: number): number
    return if v >= 0 then (v + 0.5) // 1 else -((0.5 - v) // 1)
end

-- Ray target along `angle` within `SHRAPNEL_RADIUS`, stepped inward until a
-- live map tile exists so launches near a map edge keep their heading.
local function ray_target(at: TileAddress, at_x: number, at_y: number, at_z: number, angle: number): TileAddress
    local ca = math.cos(angle)
    local sa = math.sin(angle)
    for r = SHRAPNEL_RADIUS, 1, -1 do
        local tx = at_x + round_sym(ca * r)
        local ty = at_y + round_sym(sa * r)
        local tile = sim.map_tile(at, tx, ty, at_z)
        if tile ~= nil then
            return tile
        end
    end
    return at
end

-- Shrapnel volley: fifteen pellets spawned and launched via `sim.entity.launch`
-- (`items/weapons/shrapnel.luau`), their shards laid where each pellet rests.
function blast.burst(at: TileAddress): ()
    local count = residue_kinds.pellets_per_volley
    local base_angle = burst_seq * GOLDEN_ANGLE
    burst_seq += 1
    local step = (2 * math.pi) / count
    local at_x, at_y, at_z = at.x, at.y, at.z
    for i = 0, count - 1 do
        local target = ray_target(at, at_x, at_y, at_z, base_angle + i * step)
        sim.entity.spawn({
            definition = "shrapnel",
            at = at,
            token = target.x .. "," .. target.y .. "," .. target.z,
        })
    end
end

local function ground_tiles(at: TileAddress): { TileAddress }
    local ring = table.create(8) :: { TileAddress }
    local center_share = residue_kinds.cloudy_per_blast - 8 * RING_SHARE
    local at_x, at_y, at_z = at.x, at.y, at.z
    for dy = -1, 1 do
        for dx = -1, 1 do
            local share = if dx == 0 and dy == 0 then center_share else RING_SHARE
            local target: TileAddress? = at
            if dx ~= 0 or dy ~= 0 then
                target = sim.map_tile(at, at_x + dx, at_y + dy, at_z)
                if target ~= nil then
                    ring[#ring + 1] = target
                end
            end
            if target ~= nil then
                sim.residue.deposit({
                    at = target,
                    kind = residue_kinds.cloudy_kind,
                    amount = share,
                })
            end
        end
    end
    return ring
end

local function cast_center(at: TileAddress, size: BlastSize?): ()
    bloodshed.note_blast(at)
    local scale = if size ~= nil and size.light > 1 then size.light else 1
    sim.visual.emit({ effect = BLAST_EFFECT, at = at, scale = scale })
    sim.sound.play({ sound = "explosion", at = at })
    -- A hotspot per flame tile (tg explosions.dm:703-704) at the spark's heat.
    ignition.expose(at, ignition.SPARK_K)
end

function blast.cast(at: TileAddress, size: BlastSize?): ()
    cast_center(at, size)
    local at_x, at_y, at_z = at.x, at.y, at.z
    for dy = -1, 1 do
        for dx = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                local near = sim.map_tile(at, at_x + dx, at_y + dy, at_z)
                if near ~= nil then
                    ignition.expose(near, ignition.SPARK_K)
                end
            end
        end
    end
end

function blast.ground_and_cast(at: TileAddress): ()
    local ring = ground_tiles(at)
    cast_center(at, nil)
    for _, near in ring do
        ignition.expose(near, ignition.SPARK_K)
    end
end

return blast
