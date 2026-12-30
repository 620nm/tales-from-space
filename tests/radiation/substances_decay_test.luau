-- Radioactive substance calibration, decay chains, air/water attenuation, and
-- internal-vs-external exposure checks (docs/RADIATION.md).
--
-- Covers:
--   1. AC 1: 1 g Ra-226 in open air reads 8.2 mGy/h at 1 m (within 15%) and
--      one quarter of that at 2 m, with alpha and beta stopped by 1 m of air.
--   2. AC 3 substance physics: pure alpha (`polonium`) and pure beta
--      (`tritium` T2, `tritiated_water` T2O, 2 decays per molecule) emit at
--      cited power in vacuum (`w_R = 20` for alpha, `w_R = 1` for beta), are
--      stopped/heavily attenuated by open air, read zero outside a vessel in
--      open air, and deliver internal alpha dose when ingested once body `dose`
--      is declared on `human` (`t.radiation_body_dose`).
--   3. Decay chain transmutation and stoichiometry across `radon -> polonium
--      + 3 helium`, `polonium -> lead + helium`, `tritium -> 2 helium`,
--      `tritiated_water -> 2 helium + 0.5 o2`, and `uranium -> radium + 3 helium`.
--   4. Tuned `uf6` gamma calibration (40 mol bare at 1 m ~17.3-17.6 mGy/h, far
--      below lethal 7.7 Gy/h) and `water` real-mass shielding
--      (`shielding_material = "water"` cutting fast neutrons harder than 1 MeV
--      gamma per kg).

local composition = require("@helpers/composition")

local LN2 = math.log(2.0)
local PI = math.pi
local GY_S_TO_MGY_H = 3600000.0
local RADIUM_1G_MOL = 1.0 / 226.0
local T2_BETA_W_PER_MOL = (LN2 / 3.887896e8) * 1.096459e9
local PO_ALPHA_W_PER_MOL = (LN2 / 1.19556864e7) * 5.216962e11 * 0.981

local function require_read(target: SpecRadiationTarget, label: string): SpecRadiationRead
    local reading = t.radiation_read(target)
    if reading == nil then
        error(label .. ": expected radiation reading, got nil")
    end
    return reading
end

local function kind_gy_s(reading: SpecRadiationRead, kind: string): number
    local entry = reading.by_kind[kind]
    if entry == nil then
        return 0.0
    end
    return entry.rate_gy_s
end

local function kind_sv_s(reading: SpecRadiationRead, kind: string): number
    local entry = reading.by_kind[kind]
    if entry == nil then
        return 0.0
    end
    return entry.rate_sv_s
end

local function assert_near(got: number, want: number, tol: number, label: string): ()
    if math.abs(got - want) > tol then
        error(label .. ": got " .. tostring(got) .. ", wanted " .. tostring(want) .. " (+/- " .. tostring(tol) .. ")")
    end
end

local function assert_rel(got: number, want: number, rel: number, label: string): ()
    assert_near(got, want, math.abs(want) * rel, label)
end

-- ---------------------------------------------------------------------------
-- 1. AC 1: 1 g Ra-226 in open air reads 8.2 mGy/h at 1 m (+/- 15%) and 1/4 at 2 m.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "radium benchmark room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "ra_1g_air": (
            rows: [
                ("o2", 26.1914),
                ("n2", 98.5295),
                ("radium", 0.004424778761061947),
            ],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [(5, 2, "player_spawn")],
            painted: [(1, 1, "ra_1g_air")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0,
    "free_build"
)
t.radiation_step_pass(1.0)

local ra_1m = require_read({ x = 2, y = 1 }, "1 g Ra-226 at 1 m")
local ra_2m = require_read({ x = 3, y = 1 }, "1 g Ra-226 at 2 m")
local ra_1m_mgy_h = ra_1m.rate_gy_s * GY_S_TO_MGY_H

assert_rel(ra_1m_mgy_h, 8.2, 0.15, "AC 1: 1 g Ra-226 at 1 m in open air within 15% of 8.2 mGy/h")
assert_near(kind_gy_s(ra_1m, "alpha"), 0.0, 1e-12, "1 m of open air stops Ra-226 chain alpha")
assert_near(kind_gy_s(ra_1m, "beta"), 0.0, 1e-9, "1 m of open air attenuates Ra-226 chain beta below cutoff")
assert_rel(kind_gy_s(ra_1m, "gamma"), ra_1m.rate_gy_s, 1e-3, "gamma accounts for >99.9% of open-air dose at 1 m")
assert_rel(ra_1m.rate_sv_s, ra_1m.rate_gy_s, 1e-6, "gamma weighting factor w_R = 1")
assert_rel(ra_2m.rate_gy_s, 0.25 * ra_1m.rate_gy_s, 0.03, "AC 1: 2 m reading is one quarter of 1 m")
local booked_ra = t.matter_totals()
assert_near(booked_ra.substances.radium or 0.0, RADIUM_1G_MOL, 1e-9, "1 g radium is booked")

-- ---------------------------------------------------------------------------
-- 2. AC 3 substance physics: pure alpha (`polonium`) in vacuum vs open air.
-- ---------------------------------------------------------------------------
local function run_single_source_room(blend_rows: string, fill_air: boolean): SpecRadiationRead
    local air_rows = if fill_air then '("o2", 26.1914), ("n2", 98.5295), ' else ""
    local bg_blend = if fill_air then "air_room" else "vac_room"
    local bg_rows = if fill_air then '("o2", 26.1914), ("n2", 98.5295)' else ""
    local ron = "("
        .. 'name: "source bench",'
        .. 'legend: { '
        .. "'.': (composition: (components: [(component: \"station_base\"), (component: \"floor_tiles\")])), "
        .. "'#': (composition: (components: [(component: \"station_base\"), (component: \"wall\")])), "
        .. "},"
        .. "blends: {"
        .. '"src": (rows: [' .. air_rows .. blend_rows .. '], temperature_k: 293.15, amount: total),'
        .. '"' .. bg_blend .. '": (rows: [' .. bg_rows .. '], temperature_k: 293.15, amount: total),'
        .. "},"
        .. "levels: [("
        .. 'rows: ["#####", "#...#", "#####"],'
        .. 'structures: [(3, 1, "player_spawn")],'
        .. 'painted: [(1, 1, "src"), (2, 1, "' .. bg_blend .. '"), (3, 1, "' .. bg_blend .. '")],'
        .. ")],"
        .. 'roof: [".....", ".....", "....."],'
        .. ")"
    t.world(ron, 0, "free_build")
    -- Step radiation at tick 0 before atmos flow advects gas from (1, 1) into vacuum.
    t.radiation_step_pass(1.0)
    return require_read({ x = 2, y = 1 }, "1 m source reading")
end

local po_vac = run_single_source_room('("polonium", 0.001)', false)
local want_po_gy_s = (0.001 * PO_ALPHA_W_PER_MOL / (4.0 * PI)) * 0.010
assert_rel(kind_gy_s(po_vac, "alpha"), want_po_gy_s, 0.02, "bare Po-210 alpha rate at 1 m in vacuum")
assert_rel(kind_sv_s(po_vac, "alpha"), 20.0 * kind_gy_s(po_vac, "alpha"), 1e-6, "alpha weighting factor w_R = 20")
assert_near(kind_gy_s(po_vac, "gamma"), 0.0, 1e-12, "Po-210 emits no gamma")

local po_air = run_single_source_room('("polonium", 0.001)', true)
assert_near(po_air.rate_gy_s, 0.0, 1e-12, "1 m of open air stops Po-210 alpha completely")

-- ---------------------------------------------------------------------------
-- 3. AC 3 tritium (T2) and tritiated_water (T2O): 2 decays per molecule,
--    pure beta (`w_R = 1`), heavily attenuated by open air.
-- ---------------------------------------------------------------------------
local t2_vac = run_single_source_room('("tritium", 0.1)', false)
local want_t2_gy_s = (0.1 * T2_BETA_W_PER_MOL / (4.0 * PI)) * 0.010
assert_rel(kind_gy_s(t2_vac, "beta"), want_t2_gy_s, 0.02, "T2 counts two tritium beta decays per mole")
assert_rel(t2_vac.rate_sv_s, t2_vac.rate_gy_s, 1e-6, "beta weighting factor w_R = 1")
assert_near(kind_gy_s(t2_vac, "gamma"), 0.0, 1e-12, "T2 emits no gamma")

local t2o_vac = run_single_source_room('("tritiated_water", 0.1)', false)
assert_rel(kind_gy_s(t2o_vac, "beta"), kind_gy_s(t2_vac, "beta"), 0.02, "T2O matches T2 per-mole beta emission")

local t2_air = run_single_source_room('("tritium", 0.1)', true)
if t2_air.rate_gy_s <= 0.0 or t2_air.rate_gy_s >= t2_vac.rate_gy_s * 1e-3 then
    error(
        "1 m of open air must attenuate 0.1 mol T2 beta by >1000x while staying measurable, got "
            .. tostring(t2_air.rate_gy_s)
            .. " vs "
            .. tostring(t2_vac.rate_gy_s)
    )
end

-- Sealed vessel in open air reads zero outside for alpha; once `human` declares
-- `dose` (P136.19), sipping the bottle also verifies direct internal alpha
-- exposure (`w_R = 20`, `internal_outward_fraction = 0`).
t.world(
    [==[(
    name: "sealed bottle alpha check",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "po_sip": (rows: [("water", 0.5), ("polonium", 0.0001)], temperature_k: 293.15, amount: total),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(2, 1, "bottle", { "blend": "po_sip" })],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0,
    "free_build"
)
local player = t.join()
t.tick()
t.radiation_step_pass(1.0)

local outside_bottle = require_read({ x = 1, y = 1 }, "outside sealed polonium bottle")
assert_near(outside_bottle.rate_gy_s, 0.0, 1e-12, "AC 3: alpha inside a sealed bottle reads zero outside")

local body_dose_before = t.radiation_body_dose(player)
if body_dose_before ~= nil then
    assert_near(body_dose_before.rate_sv_s, 0.0, 1e-12, "body takes zero dose before opening bottle")
    local bottle_target = t.target_at(player, 2, 1, "bottle")
    if bottle_target == nil then
        error("expected bottle target at (2, 1)")
    end
    t.click(player, 2, 1, bottle_target)
    t.run_ticks(2)
    composition.click_deck(player, 1, 1)
    t.run_ticks(2)
    local circ_po = t.circulation(player).polonium or 0.0
    assert(
        circ_po > 0.0,
        "AC 3: sipping the bottle must move polonium into circulation, got " .. tostring(circ_po)
    )
    t.radiation_step_pass(1.0)
    local body_dose_after = t.radiation_body_dose(player)
    if body_dose_after == nil then
        error("expected body dose readout after ingestion")
    end
    if body_dose_after.rate_sv_s <= 1e-3 or body_dose_after.burden_sv <= 1e-3 then
        error("AC 3: ingested alpha must deliver heavy internal Sv dose, got " .. tostring(body_dose_after.rate_sv_s))
    end
end

-- ---------------------------------------------------------------------------
-- 4. Decay chain transmutation & exact stoichiometry over 1 hour (3600 s).
--    Samples sit in a shut 2000 L canister (ECS `MatterStore`) inside a vacuum
--    room so `evolve_holder_decay` commits exact analytical decay without room
--    air contaminating daughter mole counts.
-- ---------------------------------------------------------------------------
local STEP_S = 3600.0

local function run_chain_step(rows_ron: string): { [string]: number }
    local ron = "("
        .. 'name: "decay chain canister",'
        .. 'legend: { '
        .. "'.': (composition: (components: [(component: \"station_base\"), (component: \"floor_tiles\")])), "
        .. "'#': (composition: (components: [(component: \"station_base\"), (component: \"wall\")])), "
        .. "},"
        .. "blends: {"
        .. '"vac": (rows: [], temperature_k: 293.15, amount: total),'
        .. '"sample": (rows: [(' .. rows_ron .. '), ("n2", 10.0)], temperature_k: 293.15, amount: total),'
        .. "},"
        .. "levels: [("
        .. 'rows: ["###", "#.#", "###"],'
        .. 'structures: [(1, 1, "player_spawn"), (1, 1, "canister", "displaced", { "blend": "sample" })],'
        .. 'painted: [(1, 1, "vac")],'
        .. ")],"
        .. 'roof: ["...", "...", "..."],'
        .. ")"
    t.world(ron, 0, "free_build")
    t.radiation_step_pass(STEP_S)
    return t.matter_totals().substances
end

-- 4a. Radon -> polonium + 3 helium (with tiny polonium -> lead tail).
local rn_after = run_chain_step('"radon", 0.0001')
local rn_now = rn_after.radon or 0.0
local po_from_rn = rn_after.polonium or 0.0
local pb_from_rn = rn_after.lead or 0.0
local rn_decayed = 0.0001 - rn_now
local want_rn_decayed = 0.0001 * (1.0 - math.exp(-LN2 * STEP_S / 3.303504e5))
assert_near(rn_now + po_from_rn + pb_from_rn, 0.0001, 1e-9, "radon chain conserves heavy atoms")
assert_near(rn_decayed, want_rn_decayed, 2e-9, "radon decays at 3.8235 d half-life")
assert_near(rn_after.helium or 0.0, 3.0 * rn_decayed + pb_from_rn, 2e-9, "radon produces 3 He per decay")

-- 4b. Polonium -> lead + helium.
local po_after = run_chain_step('"polonium", 0.001')
local po_now = po_after.polonium or 0.0
local pb_now = po_after.lead or 0.0
local want_po_decayed = 0.001 * (1.0 - math.exp(-LN2 * STEP_S / 1.19556864e7))
assert_near(po_now + pb_now, 0.001, 1e-9, "polonium -> lead conserves heavy atoms")
assert_near(pb_now, want_po_decayed, 2e-9, "polonium decays at 138.376 d half-life")
assert_near(po_after.helium or 0.0, pb_now, 1e-9, "polonium produces 1 He per decay")

-- 4c. Tritium -> 2 helium; tritiated_water -> 2 helium + 0.5 o2.
local t2_after = run_chain_step('"tritium", 1.0')
local t2_decayed = 1.0 - (t2_after.tritium or 0.0)
local want_t2_decayed = 1.0 - math.exp(-LN2 * STEP_S / 3.887896e8)
assert_near(t2_decayed, want_t2_decayed, 2e-9, "tritium decays at 12.32 yr half-life")
assert_near(t2_after.helium or 0.0, 2.0 * t2_decayed, 2e-9, "tritium produces 2 He per T2")

local t2o_after = run_chain_step('"tritiated_water", 1.0')
local t2o_decayed = 1.0 - (t2o_after.tritiated_water or 0.0)
assert_near(t2o_decayed, want_t2_decayed, 2e-9, "tritiated_water matches 12.32 yr half-life")
assert_near(t2o_after.helium or 0.0, 2.0 * t2o_decayed, 2e-9, "tritiated_water produces 2 He per T2O")
assert_near(t2o_after.o2 or 0.0, 0.5 * t2o_decayed, 1e-9, "tritiated_water releases 0.5 O2 per T2O")

-- 4d. Uranium -> radium + 3 helium (362 yr tuned half-life).
local u_after = run_chain_step('"uranium", 10.0')
local u_now = u_after.uranium or 0.0
local ra_from_u = (u_after.radium or 0.0) + (u_after.radon or 0.0) + (u_after.polonium or 0.0) + (u_after.lead or 0.0)
local want_u_decayed = 10.0 * (1.0 - math.exp(-LN2 * STEP_S / 1.1422851e10))
assert_near(u_now + ra_from_u, 10.0, 1e-9, "uranium -> radium conserves heavy atoms")
assert_near(10.0 - u_now, want_u_decayed, 2e-9, "uranium decays at 362 yr tuned half-life")
assert_near(u_after.helium or 0.0, 3.0 * (10.0 - u_now), 2e-9, "uranium produces 3 He per decay")

-- ---------------------------------------------------------------------------
-- 5. UF6 tuned gamma share (40 mol at 1 m ~17.3-17.6 mGy/h, NOT 7.7 Gy/h) and
--    real-mass `water` shielding (`shielding_material = "water"`).
-- ---------------------------------------------------------------------------
local uf6_40_air = run_single_source_room('("uf6", 40.0)', true)
local uf6_mgy_h = uf6_40_air.rate_gy_s * GY_S_TO_MGY_H
if uf6_mgy_h < 14.0 or uf6_mgy_h > 22.0 then
    error("40 mol UF6 at 1 m should read ~17.3-17.6 mGy/h, got " .. tostring(uf6_mgy_h))
end
assert_near(kind_gy_s(uf6_40_air, "alpha"), 0.0, 1e-12, "1 m of open air stops UF6 alpha")

local function read_through_mid_tile(mid_rows: string): SpecRadiationRead
    local ron = "("
        .. 'name: "water shield lane",'
        .. 'legend: { '
        .. "'.': (composition: (components: [(component: \"station_base\"), (component: \"floor_tiles\")])), "
        .. "'#': (composition: (components: [(component: \"station_base\"), (component: \"wall\")])), "
        .. "},"
        .. "blends: {"
        .. '"vac": (rows: [], temperature_k: 293.15, amount: total),'
        .. '"mid": (rows: [' .. mid_rows .. '], temperature_k: 293.15, amount: total),'
        .. "},"
        .. 'levels: [(rows: ["#####", "#...#", "#####"], structures: [(3, 1, "player_spawn")], painted: [(1, 1, "vac"), (2, 1, "mid"), (3, 1, "vac")])],'
        .. 'roof: [".....", ".....", "....."],'
        .. ")"
    t.world(ron, 0, "free_build")
    local refusal = t.radiation_set_source({ x = 1, y = 1 }, { gamma = 1.0, neutron = 1.0 })
    if refusal ~= nil then
        error("radiation_set_source refused: " .. refusal)
    end
    t.radiation_step_pass(1.0)
    return require_read({ x = 3, y = 1 }, "shield lane reading")
end

local dry_lane = read_through_mid_tile("")
local wet_lane = read_through_mid_tile('("water", 100000.0)')
-- 100,000 mol water * 0.018015 kg/mol = 1801.5 kg in 3 m3 -> 600.5 kg/m2 across 1 m.
local sigma_water = 100000.0 * 0.018015 / 3.0
local want_gamma_ratio = math.exp(-0.007072 * sigma_water)
local want_neutron_ratio = math.exp(-0.01030 * sigma_water)
local got_gamma_ratio = kind_gy_s(wet_lane, "gamma") / kind_gy_s(dry_lane, "gamma")
local got_neutron_ratio = kind_gy_s(wet_lane, "neutron") / kind_gy_s(dry_lane, "neutron")

assert_rel(got_gamma_ratio, want_gamma_ratio, 0.02, "water cuts gamma by exp(-0.007072 * sigma)")
assert_rel(got_neutron_ratio, want_neutron_ratio, 0.02, "water cuts fast neutrons by exp(-0.01030 * sigma)")
if got_neutron_ratio >= got_gamma_ratio then
    error("hydrogenous water must attenuate fast neutrons more strongly than 1 MeV gamma per kg")
end
