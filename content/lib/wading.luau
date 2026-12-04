-- Wading, swimming and drowning in standing liquid: tg's water turf
-- (code/game/turfs/open/water.dm) and swimming element
-- (code/datums/elements/swimming_tile.dm). `BANDS` prices a step off a
-- tile by the liquid standing on it; a body that steps into swimming depth
-- gets a pass every `SWIM.interval_s` while there, and lying in it without
-- internals it drowns through the oxy pool and the breathing role.
-- NOT PORTED: stamina, athletics, swimmer traits and the high-gravity
-- doubling (swimming_tile.dm:79-101,145-153): this pack has none of them.
local airborne = require("@lib/medical/airborne")
local tile_geometry = require("@lib/tile_geometry")

export type WadingBand = {
    key: string,
    -- The least depth, in meters of liquid over the tile's floor.
    min_depth_m: number,
    -- Seconds added to every step taken FROM a tile this deep.
    step_add_s: number,
    -- Whether a body in it gets the swimming pass.
    swims: boolean,
}

local wading = {}

-- Deepest first. tg's water turf has `slowdown = 1` (water.dm:9), one
-- decisecond on a step off it (living_movement.dm:83-90); deep water adds
-- `swimming_deep` 7 on top (movespeed/modifiers/mobs.dm:180-182, added at
-- swimming_tile.dm:131), so 0.1 s and 0.8 s. tg's depth is the turf's type;
-- these thresholds are this pack's: a sea's 0.5 m shallows wade, its 1.5 m
-- swims, a 1 m lake wades, and a spill under 0.2 m is a puddle.
wading.BANDS = {
    { key = "swimming", min_depth_m = 1.2, step_add_s = 0.8, swims = true },
    { key = "wading", min_depth_m = 0.2, step_add_s = 0.1, swims = false },
} :: { WadingBand }

-- Pack-data viscosity curve scaling `step_add_s`: water (~1.002 mPa*s) is
-- 1.0x; thicker liquids (blood ~4, syrup/concentrated acid ~24, honey-thick)
-- slow steps monotonically up to `max_scale`.
wading.VISCOSITY = {
    reference_mpa_s = 1.002,
    log_slope = 0.38,
    min_scale = 0.75,
    max_scale = 4.0,
}

function wading.viscosity_scale(viscosity_mpa_s: number): number
    if type(viscosity_mpa_s) ~= "number" or not (viscosity_mpa_s > 0) then
        return 1.0
    end
    local cfg = wading.VISCOSITY
    local raw = 1.0 + cfg.log_slope * math.log(viscosity_mpa_s / cfg.reference_mpa_s)
    return math.clamp(raw, cfg.min_scale, cfg.max_scale)
end

-- The swimming status effect's numbers (swimming_tile.dm:113-169).
wading.SWIM = {
    -- tick_interval = 5 SECONDS (swimming_tile.dm:118).
    interval_s = 5,
    -- ticking_oxy_damage 2 (water.dm:40), times the seconds of the pass
    -- (swimming_tile.dm:166).
    oxy_per_s = 2,
    -- drowning_process_probability 20 (swimming_tile.dm:124,149).
    lose_breath_chance = 0.2,
    -- `losebreath += oxygen_per_interval` (swimming_tile.dm:167-168): two
    -- breaths missed, each one of tg's breath periods (SSmobs 2 s x
    -- `next_breath` 4, the engine's docs/matter-world/breathing.md).
    lost_breaths = 2,
    breath_period_s = 8,
    -- The capacity this pack's breath pass reads (bodies/human.luau).
    breath_capacity = "breathing",
}

-- Milliliters of liquid that stand one meter deep over a tile's floor.
local ML_PER_M_DEPTH = tile_geometry.width_m * tile_geometry.depth_m * 1e6
local LOSE_BREATH_PURPOSE = "wading.lose_breath"

-- A contribute handler must answer a table; this one adds nothing.
local NO_COST = {}

-- Standing liquid depth on any tile (ground or deck), used by the swim pass
-- and each swim-tick recheck. Weightless liquid floats rather than standing.
local function depth_m(at: TileAddress): number
    if sim.matter.liquid_settling(at) ~= "settled" then
        return 0
    end
    local read = sim.matter_read(at.matter)
    if read == nil then
        return 0
    end
    local ml = 0
    for _, phases in pairs(read.contents) do
        ml += phases.liquid_ml or 0
    end
    return ml / ML_PER_M_DEPTH
end

-- The `layer = "support"` components of content/compositions.luau that
-- stand above a tile's liquid (not plating, which seals the ground): a body
-- on one is out of the water, so it neither wades nor swims.
wading.RAISED_SUPPORTS = { "catwalk", "lattice" }

local function held_above_liquid(at: TileAddress): boolean
    for _, component in ipairs(wading.RAISED_SUPPORTS) do
        if sim.has_component(at, component) then
            return true
        end
    end
    return false
end

local function same_tile(a: TileAddress?, b: TileAddress): boolean
    return a ~= nil and a.absolute_x == b.absolute_x and a.absolute_y == b.absolute_y and a.z == b.z
end

-- Height in meters of the tallest climbable structure currently supporting
-- `body` on `at`, or 0 when standing directly on the tile.
local function support_elevation_m(body: Handle, at: TileAddress): number
    local tallest = 0
    for _, candidate in ipairs(sim.query.range(at, 0, {})) do
        if
            candidate.alive
            and candidate.climbable ~= nil
            and same_tile(candidate.tile, at)
            and sim.is_supported_by(body, candidate)
        then
            local h = sim.entity.height_m(candidate) or 1.0
            if h > tallest then
                tallest = h
            end
        end
    end
    return tallest
end

local function band_for_depth(depth: number): WadingBand?
    for _, band in ipairs(wading.BANDS) do
        if depth >= band.min_depth_m then
            return band
        end
    end
    return nil
end

local function effective_depth_m(body: Handle, at: TileAddress, raw_depth: number): number
    if raw_depth <= 0 or held_above_liquid(at) then
        return 0
    end
    return math.max(0, raw_depth - support_elevation_m(body, at))
end

-- `move.cross` contribute on a body plan: a step costs the band of the
-- tile it leaves, scaled by the mixed liquid viscosity the engine supplies
-- on `move.cross`. `move_cost` is seconds; settlement converts once.
function wading.on_cross(ev: MoveCrossPayload): { [string]: any }
    if band_for_depth(ev.liquid_depth_m) == nil then
        return NO_COST
    end
    if sim.matter.liquid_settling(ev.from) ~= "settled" then
        return NO_COST
    end
    local band = band_for_depth(effective_depth_m(ev.mover, ev.from, ev.liquid_depth_m))
    if band == nil then
        return NO_COST
    end
    return { move_cost = { add = band.step_add_s * wading.viscosity_scale(ev.liquid_viscosity_mpa_s) } }
end

type Swimmer = { body: Handle, generation: number, due_tick: number }

-- Ephemeral: a lost entry only means the next step or life pass restarts it.
local swimmers: { Swimmer } = {}

local function swimmer_of(body: Handle): Swimmer?
    local found: Swimmer? = nil
    for index = #swimmers, 1, -1 do
        local swimmer = swimmers[index]
        if not swimmer.body.alive then
            swimmer.generation += 1
            table.remove(swimmers, index)
        elseif swimmer.body == body then
            found = swimmer
        end
    end
    return found
end

local function forget(swimmer: Swimmer): ()
    for index, held in ipairs(swimmers) do
        if held == swimmer then
            table.remove(swimmers, index)
            return
        end
    end
end

local function stop_swim(body: Handle): ()
    local swimmer = swimmer_of(body)
    if swimmer ~= nil then
        swimmer.generation += 1
        forget(swimmer)
    end
end

-- The tile a body stands on; nil while something contains it, which
-- takes it out of the water as tg's turf Exited does (swimming_tile.dm:66-69).
local function standing_tile(body: Handle): TileAddress?
    return body.tile
end

local function swim_depth_for(body: Handle, at: TileAddress?): number?
    if at == nil then
        return nil
    end
    local raw = depth_m(at)
    if band_for_depth(raw) == nil then
        return nil
    end
    local eff = effective_depth_m(body, at, raw)
    local band = band_for_depth(eff)
    if band ~= nil and band.swims then
        return eff
    end
    return nil
end

-- tg's exemptions (swimming_tile.dm:156-165): a standing body keeps its head
-- out while water is below its height, a body that does not breathe cannot
-- drown, and internals breathe for it.
local function drowning(body: Handle, depth: number): boolean
    local reading = sim.body.read(body)
    if reading == nil or reading.animate ~= true then
        return false
    end
    local height_m = sim.entity.height_m(body) or 2.0
    if reading.posture ~= "lying" and depth < height_m then
        return false
    end
    if sim.capacity(body, wading.SWIM.breath_capacity) == nil then
        return false
    end
    return not airborne.uses_internals(body)
end

local function swim_pass(body: Handle, depth: number): ()
    if not drowning(body, depth) then
        return
    end
    local swim = wading.SWIM
    sim.damage.apply({ target = body, amounts = { oxy = swim.oxy_per_s * swim.interval_s } })
    -- A missed breath is the breathing role reading 0 (bodies/human.luau).
    if sim.random_for(LOSE_BREATH_PURPOSE, body) < swim.lose_breath_chance then
        sim.body.mod_capacity({
            entity = body,
            capacity = swim.breath_capacity,
            mult = 0,
            seconds = swim.lost_breaths * swim.breath_period_s,
        })
    end
end

-- Arriving or standing in swimming depth starts the body's pass unless one
-- already runs (dip_in, swimming_tile.dm:46-63,76-101); leaving cancels it
-- immediately so re-entering starts a fresh interval.
local function start_swim(body: Handle): ()
    local now = sim.tick()
    local swimmer = swimmer_of(body)
    if swimmer ~= nil and now <= swimmer.due_tick then
        return
    end
    if swimmer == nil then
        swimmer = { body = body, generation = 0, due_tick = 0 }
        table.insert(swimmers, swimmer)
    end
    local held = swimmer :: Swimmer
    held.generation += 1
    local generation = held.generation
    local interval = sim.ticks(wading.SWIM.interval_s)
    held.due_tick = now + interval + 1
    sim.spawn_task(body, function()
        while held.generation == generation do
            sim.sleep(wading.SWIM.interval_s)
            -- A step that restarted or canceled the pass while this one slept owns it now.
            if held.generation ~= generation then
                break
            end
            if not body.alive then
                break
            end
            local depth = swim_depth_for(body, standing_tile(body))
            if depth == nil then
                break
            end
            held.due_tick = sim.tick() + interval
            swim_pass(body, depth)
        end
        if held.generation == generation then
            forget(held)
        end
    end)
end

local function sync_swim(body: Handle): ()
    if not body.alive then
        stop_swim(body)
        return
    end
    if swim_depth_for(body, standing_tile(body)) == nil then
        stop_swim(body)
        return
    end
    start_swim(body)
end

-- `move.cross.done` react on a body plan: sync swim state on the body's live tile.
function wading.on_cross_done(ev: MoveCrossDonePayload): ()
    if ev.outcome == "completed" then
        sync_swim(ev.mover)
    end
end

-- `motion.land.done` react on a body plan: a fall into swimming depth
-- (a fall runs no `move.cross`).
function wading.on_land_done(ev: MotionLandDonePayload): ()
    if ev.outcome == "completed" and ev.actor.kind == "body" then
        sync_swim(ev.actor)
    end
end

-- `mob.life` react on a body plan: catches flooding in place, catwalk removal,
-- external moves/transfers, and spawning into deep water.
function wading.on_life(ev: MobLifePayload): ()
    sync_swim(ev.entity)
end

return wading
