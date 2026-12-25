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
wading.SWIM_TIMER = "lunatic/tfs:wading_swim"
wading.SWIM_MIN_DEPTH_M = 1.2

-- Deepest first. tg's water turf has `slowdown = 1` (water.dm:9), one
-- decisecond on a step off it (living_movement.dm:83-90); deep water adds
-- `swimming_deep` 7 on top (movespeed/modifiers/mobs.dm:180-182, added at
-- swimming_tile.dm:131), so 0.1 s and 0.8 s. tg's depth is the turf's type;
-- these thresholds are this pack's: a sea's 0.5 m shallows wade, its 1.5 m
-- swims, a 1 m lake wades, and a spill under 0.2 m is a puddle.
local BANDS: { WadingBand } = {
    { key = "swimming", min_depth_m = wading.SWIM_MIN_DEPTH_M, step_add_s = 0.8, swims = true },
    { key = "wading", min_depth_m = 0.2, step_add_s = 0.1, swims = false },
}
wading.BANDS = BANDS

-- Pack-data viscosity curve scaling `step_add_s`: water (~1.002 mPa*s) is
-- 1.0x; thicker liquids (blood ~4, syrup/concentrated acid ~24, honey-thick)
-- slow steps monotonically up to `max_scale`.
local VISCOSITY = {
    reference_mpa_s = 1.002,
    log_slope = 0.38,
    min_scale = 0.75,
    max_scale = 4.0,
}
wading.VISCOSITY = VISCOSITY

local function viscosity_scale(viscosity_mpa_s: number): number
    if type(viscosity_mpa_s) ~= "number" or not (viscosity_mpa_s > 0) then
        return 1.0
    end
    local raw = 1.0 + VISCOSITY.log_slope * math.log(viscosity_mpa_s / VISCOSITY.reference_mpa_s)
    return if raw < VISCOSITY.min_scale
        then VISCOSITY.min_scale
        elseif raw > VISCOSITY.max_scale then VISCOSITY.max_scale
        else raw
end
wading.viscosity_scale = viscosity_scale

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
    for _, phases in read.contents do
        ml += phases.liquid_ml or 0
    end
    return ml / ML_PER_M_DEPTH
end

-- The `layer = "support"` components of content/compositions.luau that
-- stand above a tile's liquid (not plating, which seals the ground): a body
-- on one is out of the water, so it neither wades nor swims.
local RAISED_SUPPORTS = { "catwalk", "lattice" }
wading.RAISED_SUPPORTS = RAISED_SUPPORTS

local function held_above_liquid(at: TileAddress): boolean
    for _, component in RAISED_SUPPORTS do
        if sim.has_component(at, component) then
            return true
        end
    end
    return false
end

-- Height in meters of the tallest climbable structure currently supporting
-- `body` on `at`, or 0 when standing directly on the tile.
local function support_elevation_m(body: Handle, at: TileAddress): number
    local tallest = 0
    for _, candidate in sim.query.range(at, 0, {}) do
        if candidate.alive and candidate.climbable ~= nil then
            if
                candidate.tile == at
                and sim.is_supported_by(body, candidate)
            then
                local h = sim.entity.height_m(candidate) or 1.0
                if h > tallest then
                    tallest = h
                end
            end
        end
    end
    return tallest
end

local function band_for_depth(depth: number): WadingBand?
    for _, band in BANDS do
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
    local diff = raw_depth - support_elevation_m(body, at)
    return if diff > 0 then diff else 0
end

-- `move.cross` contribute on a body plan: a step costs the band of the
-- tile it leaves, scaled by the mixed liquid viscosity the engine supplies
-- on `move.cross`. `move_cost` is seconds; settlement converts once.
function wading.on_cross(ev: MoveCrossPayload): { [string]: any }
    local raw_depth_m = ev.liquid_depth_m
    local raw_band = band_for_depth(raw_depth_m)
    if raw_band == nil then
        return NO_COST
    end
    if sim.matter.liquid_settling(ev.from) ~= "settled" then
        return NO_COST
    end
    local effective_depth = effective_depth_m(ev.mover, ev.from, raw_depth_m)
    local band = if effective_depth == raw_depth_m then raw_band else band_for_depth(effective_depth)
    if band == nil then
        return NO_COST
    end
    return { move_cost = { add = band.step_add_s * viscosity_scale(ev.liquid_viscosity_mpa_s) } }
end

local function stop_swim(body: Handle): ()
    if body.alive then
        sim.timer.cancel({ scope = body, id = wading.SWIM_TIMER })
    end
end

-- The tile a body stands on; nil while something contains it, which
-- takes it out of the water as tg's turf Exited does (swimming_tile.dm:66-69).
local function standing_tile(body: Handle): TileAddress?
    return body.tile
end

local function swim_depth(body: Handle): number?
    local at = standing_tile(body)
    if at == nil then
        return nil
    end
    local raw = depth_m(at)
    -- Supports can only lower the water line relative to the body.
    if raw < wading.SWIM_MIN_DEPTH_M then
        return nil
    end
    local eff = effective_depth_m(body, at, raw)
    local band = band_for_depth(eff)
    if band ~= nil and band.swims then
        return eff
    end
    return nil
end
wading.swim_depth = swim_depth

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
    if sim.timer.remaining({ scope = body, id = wading.SWIM_TIMER }) ~= nil then
        return
    end
    sim.timer.schedule({
        id = wading.SWIM_TIMER,
        scope = body,
        delay_seconds = wading.SWIM.interval_s,
    })
end

function wading.on_timer_fire(ev: TimerFirePayload): ()
    if ev.timer ~= wading.SWIM_TIMER then
        return
    end
    local body = ev.scope_entity
    if body == nil or not body.alive then
        return
    end
    local depth = swim_depth(body)
    if depth == nil then
        return
    end
    swim_pass(body, depth)
    sim.timer.schedule({
        id = wading.SWIM_TIMER,
        scope = body,
        delay_seconds = wading.SWIM.interval_s,
    })
end

local function sync_swim(body: Handle): ()
    if not body.alive then
        stop_swim(body)
        return
    end
    if swim_depth(body) == nil then
        stop_swim(body)
        return
    end
    start_swim(body)
end
wading.sync_swim = sync_swim

-- `move.cross.done` react on a body plan: sync swim state on the body's live tile.
function wading.on_cross_done(ev: MoveCrossDonePayload): ()
    if ev.result == "done" then
        sync_swim(ev.mover)
    end
end

-- `motion.land.done` react on a body plan: a fall into swimming depth
-- (a fall runs no `move.cross`).
function wading.on_land_done(ev: MotionLandDonePayload): ()
    if ev.result == "done" and ev.actor.kind == "body" then
        sync_swim(ev.actor)
    end
end

-- `mob.life` react on a body plan: catches flooding in place, catwalk removal,
-- external moves/transfers, and spawning into deep water.
function wading.on_life(ev: MobLifePayload): ()
    sync_swim(ev.entity)
end

return wading
