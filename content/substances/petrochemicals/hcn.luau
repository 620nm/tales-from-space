-- Hydrogen cyanide: HCN, toxic vapor and snow in the cryo-hydrocarbon sky.
--
-- interactions we use:
--   4 HCN + 5 O2 -> 4 CO2 + 2 H2O + 2 N2 (hcn_fire)
--   4 HCN + 5 O2 -> 4 CO2 + 2 H2O + 2 N2 (hcn_autoignition)
-- interactions which require catalysts:
--   4 HCN(l) -> tholin, catalyst ammonia, blocked by sulfuric_acid (hcn_polymerization)
-- interactions we know exist but don't need:
--   HCN + Cl2 -> ClCN + HCl: cyanogen chloride and HCl have no
--     substance here
--   HCN + NaOH -> NaCN + H2O: lye scrubbing; sodium cyanide has no
--     substance, and a scrubber already takes HCN out of a room
--   HCN + H2O -> HCONH2: hydrolysis to formamide is slow without an
--     acid or base, and formamide has no substance
--
-- Numbers are the NIST WebBook's for HCN (C74908): triple point
-- 259.86 K, normal boiling point 299.0 K, heat of vaporization
-- 25.22 kJ/mol at 298.85 K, heat of fusion 8.406 kJ/mol; the critical
-- temperature, 456.7 K, is CRC's. Liquid density 0.687 g/mL at 293 K (CRC); the solid's
-- 0.9 is approximate. Gas cv 27.6 is the 298 K cp of 35.9 less R; the
-- liquid's is its cp of 70.6, the solid's approximate.
--
-- The engine's PhaseCurve::boiling anchors the sublimation line at
-- the melting point on the vapor line. With pressures in Pa:
--   Pt = 101325 * exp((25220 / 8.314) * (1/299 - 1/259.86)) = 21982.7
--   Pice(200 K) = Pt * exp((33626 / 8.314) * (1/259.86 - 1/200)) = 208.44
-- Both layers carry 200 Pa of HCN, so frost can sublime. Indoors it
-- melts at 259.86 K and its vapor pressure reaches 82.3 kPa at 293 K.
--
-- WHAT IT DOES TO YOU, and where 680 000 comes from. Cyanide stops a
-- cell using the oxygen it is given, so the harm is oxy. NIOSH's IDLH
-- is 50 ppm; about 300 ppm kills within minutes. One breath (1.99 L)
-- at 100 ppm, 0.01 kPa of partial pressure, is
--   n = 10 * 0.00199 / (8.314 * 293.15) = 8.17e-6 mol
-- and `inhale = 0.9` keeps 7.35e-6 mol. Times 680 000 that is 5 oxy,
-- the `tuning.breathing.breath_heal` floor (substances/chlorine.luau): 100 ppm is
-- where it starts to show, and 300 ppm is 15 oxy a breath, 10 net,
-- down in about ten breaths. MAX_SCRIPT_HIT caps one call at 40.
-- There is no warning sentence: cyanide gives none, and the first a
-- body knows is the oxy it cannot heal.
--
-- Flow is the liquid near 293 K, approximate (CRC).
local content = {
    id = "hcn",
    name = "hydrogen cyanide",
    molar_mass = 27.025,
    cv = { solid = 46.0, liquid = 70.6, gas = 27.6 },
    phase = { melt = 259.86, boil = 299.0, l_fus = 8406, l_vap = 25220, critical = 456.7 },
    density = { solid = 0.9, liquid = 0.687 },
    flow = { viscosity = 0.2, surface_tension = 18.0, contact_angle = 15 },
    -- A 200 Pa breath outdoors delivers about 0.000215 mol. Metabolize
    -- at most 27.2 oxy per two-second pulse so the 40-damage cap never
    -- discards a large dose. Trace exposures still clear in one pulse.
    metabolism_rate = 0.00004,
    color = "#A8D4EA",
    -- Pale blue liquid and frost (HCN's faint cyan-blue cast).
    appearance = {
        liquid = { profile = "puddle", tint = "#9ACCE6" },
        solid = { profile = "snow", tint = "#B8DCF0" },
    },
    -- A thing the station is built to keep away from itself.
    dangerous = true,
    -- Where this sits in a tool that offers every substance there is
    -- (docs/MAP-PROPERTIES.md, the recipe panel): a poison nobody
    -- commissions a room with.
    relevance = 10,
    group = "poison",
    -- What a placard says about this substance alone
    -- (docs/chemistry/substances.md, `hazard`).
    -- NFPA 704 for hydrogen cyanide. A poison, so any trace counts.
    hazard = { health = 4, fire = 4, instability = 2 },
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- `mob.life`: the moles metabolized this tick, as `ev.amount`.
    script_definition:handle("mob.life", { kind = "react", route = "metabolize" }, function(ev)
        sim.damage.apply({ target = ev.entity, amounts = { oxy = ev.amount * 680000 } })
    end)
end

return content
