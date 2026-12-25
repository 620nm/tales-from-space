-- How warm a human is: the numbers of the plan's `heat` block
-- (bodies/human.luau; the engine's docs/biology/heat.md) and the body's own
-- share of holding them.
--
-- tg holds a skin and a core temperature that pull on each other; the engine
-- holds a core alone. So the normal core and the damage limits and steps are
-- tg's, and how fast a body follows the air is this pack's own: it holds 37 C
-- by itself down to 10 C of air, sinks a degree for each degree below that,
-- and takes harm in air under -30 C (about 50 s in on Mars, 210 K).
local body_heat = {}

-- BODYTEMP_NORMAL, and BODYTEMP_COLD_DAMAGE_LIMIT 40 K below it
-- (code/__DEFINES/atmospherics/atmos_mob_interaction.dm:56,90).
body_heat.NORMAL_K = 310.15
local COLD_LIMIT_K = body_heat.NORMAL_K - 40

-- A bare body closes the gap to its air with a 60 s time constant
-- (capacity over conductance, 36 / 0.6). The scale is small on purpose, so a
-- crew barely moves the heat of the room it stands in: 10 W each at 20 C.
body_heat.CAPACITY_J_PER_K = 36
local SURFACE_M2 = 1.8
local SKIN_M2K_PER_W = 3
-- The heat a body makes at rest: what 20 C of air takes from it, so that in an
-- ordinary room it sits at normal with nothing to correct.
local REST_W = 0.6 * (310.15 - 293.15)
-- What it adds by shivering and sheds by sweating, once it has strayed: 10 K
-- of air more cold than 20 C, and 27 K of air hotter than itself.
local STRAY_K = 1
local SHIVER_K_PER_S = 10 / 60
local SWEAT_K_PER_S = (17 + 27) / 60

-- COLD_DAMAGE_LEVEL_1..3: 0.25, 0.75 and 1.5 burn a second below 270, 200 and
-- 120 K (code/__DEFINES/mobs.dm:259-261; _species.dm:1232-1241). Heat follows
-- the curve at _species.dm:1205-1214, `(log2(over) - 5) / 2` a second, which
-- leaves zero 32 K over normal: sampled at its start, +90 K and +150 K. Bands
-- add up, so each row is its step.
body_heat.PLAN = {
    capacity_j_per_k = body_heat.CAPACITY_J_PER_K,
    metabolic_w = REST_W,
    initial_k = body_heat.NORMAL_K,
    surface_m2 = SURFACE_M2,
    skin_m2k_per_w = SKIN_M2K_PER_W,
    bands = {
        { id = "cold", below_k = COLD_LIMIT_K, pool = "burn", per_s = 0.25 },
        { id = "colder", below_k = 200, pool = "burn", per_s = 0.5 },
        { id = "coldest", below_k = 120, pool = "burn", per_s = 0.75 },
        { id = "hot", above_k = body_heat.NORMAL_K + 32, pool = "burn", per_s = 0.25 },
        { id = "hotter", above_k = body_heat.NORMAL_K + 90, pool = "burn", per_s = 0.5 },
        { id = "hottest", above_k = body_heat.NORMAL_K + 150, pool = "burn", per_s = 0.35 },
    },
}

-- The core of a body that has one.
function body_heat.core_k(body: Handle): number?
    local read = sim.body.read(body)
    return if read ~= nil then read.properties.core_temperature_k else nil
end

-- `mob.life`: a living body that has strayed works back toward normal. In a
-- vacuum nothing carries its own heat off, and sweating is what does.
function body_heat.on_life(ev: MobLifePayload, state: BodyRead?): ()
    local core = if state ~= nil then state.properties.core_temperature_k else body_heat.core_k(ev.entity)
    if core == nil then
        return
    end
    local gap = body_heat.NORMAL_K - core
    if gap > -STRAY_K and gap < STRAY_K then
        return
    end
    sim.body.set_temperature({
        body = ev.entity,
        kelvin = core
            + math.clamp(gap, -SWEAT_K_PER_S * ev.elapsed_seconds, SHIVER_K_PER_S * ev.elapsed_seconds),
    })
end

return body_heat
