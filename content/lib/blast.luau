-- THE BLAST, written once: what a detonation does to bodies and to the room.
--
-- Four quarters, called in detonation order. `apply` is the hurt: every
-- body within a tile and a half that the blast can reach, in two
-- Chebyshev bands off the blast tile -- the tile itself and the ring
-- round it -- with no aimed part, so each blow falls toward its
-- victim's own default zone. `ground_and_cast` lays one blast's worth of
-- center-weighted cloudy dirt and reuses the same ring for the sparks.
-- `cast` alone gives the room what it sees and hears: flash,
-- ring, sparks, shake, glow, one fire on the blast tile and the blast
-- itself, every one of them on the FOV-filtered lanes. `apply` and
-- `cast` take an optional `BlastSize` for a bigger blast; without one
-- each is exactly the grenade's. `burst` spawns shrapnel items and
-- launches each on a golden-angle spread (`items/weapons/shrapnel.luau`);
-- their own dirt -- shards -- lands where each pellet comes to rest.
--
-- The bands are the pack's own numbers, not tg's: tg's frag grenade
-- speaks in explosion radii (ex_heavy 1, ex_light 3, ex_flame 4,
-- syndieminibomb.dm:35-37) and this engine has no such system. 40 is
-- the most any handler may ask for (the engine's MAX_SCRIPT_HIT), and
-- the ring's 15/10 is a wound, not a kill. The shrapnel burst uses
-- count 15, range 10, force 14, bounces 2 (`items/weapons/shrapnel.luau`):
-- tg's shrapnel force and ricochets (shrapnel.dm:32,36) thrown to the
-- adjudicated ten tiles at less than a fifth of tg's ring count -- a
-- radius-10 ring is 80 turfs (pellet_cloud.dm:171-174) -- keeping the
-- ledger readable while the direct blast carries the kill.
local bloodshed = require("@lib/bloodshed")
local ignition = require("@lib/ignition")
local residue_kinds = require("@lib/residue_kinds")

local RADIUS = 1.5
local CENTER: { [string]: number } = { brute = 40, burn = 20 }
-- Pack-tuned: a sized blast's middle band, between the center's kill and
-- the ring's wound.
local MIDDLE: { [string]: number } = { brute = 25, burn = 15 }
local RING: { [string]: number } = { brute = 15, burn = 10 }
local SHRAPNEL_RADIUS = 10
local GOLDEN_ANGLE = 2.399963229728653
local CROSSING = "blast"
local burst_seq = 0

local blast = {}

-- A bigger blast's reach, in tg's three explosion radii (`explosion(src,
-- devastation, heavy, light)`) read as Chebyshev tiles off the blast tile,
-- each band inclusive: at most `devastation` takes the center's blows, at
-- most `heavy` the middle's, at most `light` the ring's. The fallout and the
-- flames stay on the nine tiles whatever the size: a handler with no body
-- reaches only its anchor's 3x3 for matter writes (the engine's
-- docs/luau-api/effects.md), and a write past it raises.
export type BlastSize = { devastation: number, heavy: number, light: number }

-- No size is the grenade's own blast: the tile, then the ring round it.
local GRENADE: BlastSize = { devastation = 0, heavy = 0, light = 1 }
-- The query's slack past the farthest corner, the grenade's 1.5 off root two.
local REACH_SLACK = RADIUS - math.sqrt(2)

-- The blows a body `distance` tiles off takes, or nil past the ring.
local function band(size: BlastSize, distance: number): { [string]: number }?
    if distance <= size.devastation then
        return CENTER
    elseif distance <= size.heavy then
        return MIDDLE
    elseif distance <= size.light then
        return RING
    end
    return nil
end

-- A blast reaching the first machine tears it down. Each local store spills
-- independently, even when a remote conveyor is halfway through a trip.
local WAREHOUSE: { [string]: boolean } = {
    matter_lockbox = true, matter_conveyor = true,
    department_lathe = true, recycler = true, protolathe = true,
}
table.freeze(WAREHOUSE)

-- Every body the blast can reach. The query is Euclidean, so 1.5 reaches
-- exactly the eight tiles round the blast (a diagonal is root two), and a
-- sized blast's reaches the corners of its light square (light root two);
-- the bands are Chebyshev, so the grenade's tile itself is the center and
-- everything else the ring. Machines block the wave at their near face.
function blast.apply(at: TileAddress, size: BlastSize?): ()
    bloodshed.note_blast(at)
    local bands = size or GRENADE
    local radius = if size ~= nil then size.light * math.sqrt(2) + REACH_SLACK else RADIUS
    local at_x, at_y = at.x, at.y
    -- Range groups destinations by tile. Damage is buffered, so a stack
    -- shares its band and crossing, including a blocked crossing.
    local last_tile: TileAddress? = nil
    local amounts: { [string]: number }? = nil
    for _, target in sim.query.range(at, radius, {}) do
        local tile = target.tile
        if tile ~= nil and WAREHOUSE[target.prototype or ""] then
            local distance = math.max(math.abs(tile.x - at_x), math.abs(tile.y - at_y))
            if distance <= math.max(1, bands.devastation) and sim.query.crossing(at, tile, CROSSING) then
                sim.entity.despawn({ entity = target, contents = "release" })
            end
        elseif tile ~= nil and sim.body.read(target) ~= nil then
            if tile ~= last_tile then
                last_tile = tile
                local dx = tile.x - at_x
                if dx < 0 then
                    dx = -dx
                end
                local dy = tile.y - at_y
                if dy < 0 then
                    dy = -dy
                end
                local distance = if dx > dy then dx else dy
                amounts = band(bands, distance)
                if amounts ~= nil and not sim.query.crossing(at, tile, CROSSING) then
                    amounts = nil
                end
            end
            if amounts ~= nil then
                sim.damage.apply({ target = target, amounts = amounts })
            end
        end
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

-- The shrapnel burst: fifteen pellets spawned and launched via
-- `sim.entity.launch` (`items/weapons/shrapnel.luau`), their shards laid
-- down where each pellet lands. The blast area wears its own cloudy dirt
-- instead (`ground_and_cast` below), never shards.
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

-- The fallout, grounded where the blast went off: one blast's worth
-- of cloudy dirt over the nine tiles, the ring dusted a fragment each
-- and the rest heaped on the center (7 with the reference 15). The
-- center is the tile the ash already sits on, so fallout and ash
-- agree about where the blast was. Wall tiles in the nine refuse with
-- the engine's force sentence -- dirt rests where a thing can lie --
-- and the rest still land.
local RING_SHARE = 1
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

local BLAST_EFFECT = "lunatic/tfs:blast"

-- The part the room sees: the `lunatic/tfs:blast` visual effect
-- (content/visual_effects.luau — flash, ring, sparks, shake, glow and the
-- nine-frame explosion sprite on the blast tile), scaled by a sized blast's
-- `light` reach up to each layer's native ceiling, plus the explosion sound.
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
