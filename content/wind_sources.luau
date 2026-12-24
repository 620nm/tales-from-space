-- What a shuttle's engines do to the ground round a pad
-- (the engine's docs/content-schema/wind-sources.md). The footprint is the
-- hull's own: 7 by 11 tiles or 9 by 13. `content/lib/shuttles/blast.luau`
-- starts and stops them.
--
-- Grains fly four tiles a step at most, which 8 m/s already reaches. A quarter
-- of the loose snow lifts each half second, so a covered pad is bare after about
-- five. The swirl moves nobody and settles nothing: it bends the flakes' flight
-- round the hull. It is faster than the jet so that they curl instead of
-- streaming straight off.
local timings = require("@lib/shuttles/timings")

local JET_M_S = 8
local SWIRL_M_S = 14
local REACH_TILES = 6
local LIFT = 0.25

-- The cold world's air weighs 5.3 kg/m3, so a body goes at 0.24 m/s
-- (`wind_drag_pa` in content/tuning.luau). This much at the hull's side is 0.33
-- on the first tile, 0.27 on the second and 0.21 on the third: two tiles and no
-- farther.
local TAKEOFF_PUSH_M_S = 0.36
-- The ship is up and away after this long.
local PUSH_SECONDS = 2.5
local TAKEOFF_SECONDS = 6

-- A ship kept waiting over its pad blows on. Touchdown stops it.
local HOVER_SECONDS = 600

local function takeoff(half_width: number, half_height: number)
    return {
        half_width_tiles = half_width,
        half_height_tiles = half_height,
        reach_tiles = REACH_TILES,
        keys = {
            {
                time_s = 0,
                outward_m_s = JET_M_S,
                swirl_m_s = SWIRL_M_S,
                push_m_s = TAKEOFF_PUSH_M_S,
                lift_fraction = LIFT,
            },
            {
                time_s = PUSH_SECONDS,
                outward_m_s = JET_M_S,
                swirl_m_s = SWIRL_M_S,
                push_m_s = TAKEOFF_PUSH_M_S,
                lift_fraction = LIFT,
            },
            { time_s = TAKEOFF_SECONDS },
        },
    }
end

-- No `push_m_s`: a landing crushes whoever stands under it, so its engines must
-- not carry them out of the way first.
local function landing(half_width: number, half_height: number)
    return {
        half_width_tiles = half_width,
        half_height_tiles = half_height,
        reach_tiles = REACH_TILES,
        keys = {
            { time_s = 0 },
            { time_s = timings.LANDING_BLAST_SECONDS, outward_m_s = JET_M_S, swirl_m_s = SWIRL_M_S, lift_fraction = LIFT },
            { time_s = HOVER_SECONDS, outward_m_s = JET_M_S, swirl_m_s = SWIRL_M_S, lift_fraction = LIFT },
        },
    }
end

return {
    takeoff_narrow = takeoff(3, 5),
    takeoff_wide = takeoff(4, 6),
    landing_narrow = landing(3, 5),
    landing_wide = landing(4, 6),
    -- The same hulls at a berth that faces east or west.
    takeoff_narrow_sideways = takeoff(5, 3),
    takeoff_wide_sideways = takeoff(6, 4),
    landing_narrow_sideways = landing(5, 3),
    landing_wide_sideways = landing(6, 4),
}
