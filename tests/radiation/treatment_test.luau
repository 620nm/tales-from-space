-- Radiation treatment medicines, conserved chelation, and health analyzer
-- radiological reporting (P136.20):
--   1. Synthesis of `potassium_iodide`, `pentetic_acid`, and `prussian_blue`
--      from existing pack chemistry; KI `radiation.dose` transform halving
--      ongoing dose rates; and twin acute 5.5 Sv survival where `prussian_blue`
--      + `potassium_iodide` restores the treated human while the untreated
--      control dies of severe ARS.
--   2. Internal `radium` chelation via `pentetic_acid`: circulating moles drop
--      to zero, every removed mole is conserved in an open waste beaker OR on
--      the floor tile when no open vessel is nearby, and `t.radiation_read` on
--      the waste beaker and floor tile confirms the excreted isotope remains
--      radioactive where it lands.
--   3. `health_analyzer` reporting: clean bodies and clean vessels stay free
--      of radiation warnings; affected bodies report radiation burden + live
--      dose rate, external surface film contamination, and internal circulating
--      radioisotopes privately; radioactive vessels report their isotope cargo.

local composition = require("@helpers/composition")

local ROOM_TEMP_K = 293.15

local function has_threshold(body: SpecBody, wanted: string): boolean
    for _, id in body.thresholds do
        if id == wanted then
            return true
        end
    end
    return false
end

local function has_message(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function require_body(player: number, label: string): SpecBody
    local body = t.body(player)
    if body == nil then
        error(label .. ": expected body read")
    end
    return body
end

local function require_dose(player: number, label: string): SpecRadiationBodyDose
    local dose = t.radiation_body_dose(player)
    if dose == nil then
        error(label .. ": expected body dose read")
    end
    return dose
end

local function assert_near(got: number, want: number, tol: number, label: string): ()
    if math.abs(got - want) > tol then
        error(
            label
                .. ": got "
                .. tostring(got)
                .. ", wanted "
                .. tostring(want)
                .. " (+/- "
                .. tostring(tol)
                .. ")"
        )
    end
end

local function assert_rel(got: number, want: number, rel: number, label: string): ()
    assert_near(got, want, math.abs(want) * rel, label)
end

local function sip_from_vessel(
    player: number,
    proto: string,
    fills: { { substance: string, moles: number, phase: "gas" | "liquid" | "solid" } }
): number
    local vessel_id = t.give(player, proto)
    for _, fill in fills do
        local ok = t.charge(vessel_id, fill.substance, fill.moles, {
            phase = fill.phase,
            temperature = ROOM_TEMP_K,
        })
        assert(ok, "charging " .. proto .. " with " .. fill.substance .. " failed")
    end
    t.run_ticks(1)
    local px, py = t.pos(player)
    composition.click_deck(player, px, py)
    t.run_ticks(2)
    return vessel_id
end

-- ---------------------------------------------------------------------------
-- 1A. SYNTHESIS: ALL THREE TREATMENT MEDICINES CRAFT FROM EXISTING CHEMISTRY.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "treatment synthesis bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(2, 1, "player_spawn")],
            items: [
                (1, 1, "bottle"),
                (2, 1, "bottle"),
                (3, 1, "bottle"),
            ],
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
t.set_round_flag("lunatic/tfs:breathing", false)
local chemist = t.join()
t.run_ticks(2)

local ki_bottle = assert(t.target_at(chemist, 1, 1, "bottle"), "KI synthesis bottle present")
local dtpa_bottle = assert(t.target_at(chemist, 2, 1, "bottle"), "DTPA synthesis bottle present")
local pb_bottle = assert(t.target_at(chemist, 3, 1, "bottle"), "PB synthesis bottle present")

assert(t.charge(ki_bottle, "potassium", 0.04, { phase = "solid", temperature = ROOM_TEMP_K }))
assert(t.charge(ki_bottle, "iodine", 0.02, { phase = "solid", temperature = ROOM_TEMP_K }))

assert(t.charge(dtpa_bottle, "ammonia", 0.08, { phase = "liquid", temperature = ROOM_TEMP_K }))
assert(t.charge(dtpa_bottle, "chlorine", 0.08, { phase = "liquid", temperature = ROOM_TEMP_K }))
assert(t.charge(dtpa_bottle, "carbon", 0.02, { phase = "solid", temperature = ROOM_TEMP_K }))
assert(t.charge(dtpa_bottle, "salt", 0.02, { phase = "solid", temperature = ROOM_TEMP_K }))

assert(t.charge(pb_bottle, "iron", 0.02, { phase = "solid", temperature = ROOM_TEMP_K }))
assert(t.charge(pb_bottle, "carbon", 0.02, { phase = "solid", temperature = ROOM_TEMP_K }))
assert(t.charge(pb_bottle, "potassium", 0.02, { phase = "solid", temperature = ROOM_TEMP_K }))
assert(t.charge(pb_bottle, "ammonia", 0.08, { phase = "liquid", temperature = ROOM_TEMP_K }))

t.run_seconds(30.0)

local ki_made = (assert(t.contents(ki_bottle)).potassium_iodide) or 0.0
local dtpa_made = (assert(t.contents(dtpa_bottle)).pentetic_acid) or 0.0
local pb_made = (assert(t.contents(pb_bottle)).prussian_blue) or 0.0
assert(ki_made > 0.03, "potassium + iodine synthesizes potassium_iodide: got " .. tostring(ki_made))
assert(dtpa_made > 0.03, "shelf precursors synthesize pentetic_acid: got " .. tostring(dtpa_made))
assert(pb_made > 0.03, "shelf precursors synthesize prussian_blue: got " .. tostring(pb_made))
assert(#t.script_errors() == 0, "synthesis bench runs with zero script errors")

-- ---------------------------------------------------------------------------
-- 1B. POTASSIUM IODIDE `radiation.dose` TRANSFORM HALVES ONGOING DOSE RATE.
-- ---------------------------------------------------------------------------
local TWIN_WARD = [==[(
    name: "twin radiation treatment ward",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "air": (rows: [("o2", 26.1914), ("n2", 98.5295)], temperature_k: 293.15, amount: total),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (2, 3, "player_spawn"),
            ],
            painted: [
                (1, 1, "air"), (2, 1, "air"), (3, 1, "air"),
                (1, 2, "air"), (2, 2, "air"), (3, 2, "air"),
                (1, 3, "air"), (2, 3, "air"), (3, 3, "air"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(TWIN_WARD, 0, "free_build")
local protected = t.join()
local unprotected = t.join()
t.run_ticks(2)

sip_from_vessel(protected, "beaker", {
    { substance = "potassium_iodide", moles = 0.06, phase = "liquid" },
})
t.drop(protected)
t.run_seconds(2.5)
assert(
    (t.circulation(protected).potassium_iodide or 0.0) > 0.0,
    "potassium_iodide stays active in protected circulation"
)

assert(t.radiation_set_source({ x = 2, y = 2 }, { gamma = 100.0 }) == nil)
t.radiation_step_pass(1.0)
local prot_dose = require_dose(protected, "KI protected dose")
local bare_dose = require_dose(unprotected, "unprotected twin dose")
assert(bare_dose.rate_sv_s > 1e-3, "100 W gamma at 1 m gives measurable dose rate")
assert_rel(
    prot_dose.rate_sv_s,
    bare_dose.rate_sv_s * 0.5,
    0.02,
    "active potassium_iodide halves live radiation dose rate"
)
assert_rel(
    prot_dose.lifetime_sv,
    bare_dose.lifetime_sv * 0.5,
    0.02,
    "active potassium_iodide halves committed lifetime dose"
)
assert(t.radiation_set_source({ x = 2, y = 2 }, { gamma = 0.0 }) == nil)
assert(#t.script_errors() == 0, "KI dose-rate halving bench has zero script errors")

-- ---------------------------------------------------------------------------
-- 1C. BENCH 1: IDENTICALLY IRRADIATED 5.5 Sv TWINS — TREATED WITH PRUSSIAN BLUE
--     + POTASSIUM IODIDE RECOVERS & SURVIVES WHILE UNTREATED CONTROL DIES.
-- ---------------------------------------------------------------------------
t.world(TWIN_WARD, 0, "free_build")
local treated = t.join()
local control = t.join()
t.run_ticks(2)

assert(t.radiation_set_source({ x = 2, y = 2 }, { gamma = 1.0 }) == nil)
t.radiation_step_pass(1e-6)
local unit_rate = require_dose(control, "twin calibration").rate_sv_s
assert(unit_rate > 1e-5, "expected measurable unit gamma rate at 1 m")

local ACUTE_SV = 5.5
assert(t.radiation_set_source({ x = 2, y = 2 }, { gamma = ACUTE_SV / unit_rate }) == nil)
t.radiation_step_pass(1.0)
t.tick()
assert(t.radiation_set_source({ x = 2, y = 2 }, { gamma = 0.0 }) == nil)

local treated_init = require_dose(treated, "treated initial 5.5 Sv")
local control_init = require_dose(control, "control initial 5.5 Sv")
assert_near(treated_init.burden_sv, ACUTE_SV, 0.15, "treated starts at ~5.5 Sv burden")
assert_near(control_init.burden_sv, ACUTE_SV, 0.15, "control starts at ~5.5 Sv burden")
assert(has_threshold(require_body(treated, "treated init"), "rad_severe"), "treated starts in severe ARS")
assert(has_threshold(require_body(control, "control init"), "rad_severe"), "control starts in severe ARS")

-- Treat one twin with prussian_blue + potassium_iodide; leave control untreated.
sip_from_vessel(treated, "beaker", {
    { substance = "prussian_blue", moles = 0.06, phase = "liquid" },
})
t.drop(treated)
t.run_ticks(1)
sip_from_vessel(treated, "beaker", {
    { substance = "potassium_iodide", moles = 0.06, phase = "liquid" },
})
t.drop(treated)
t.run_ticks(1)

assert((t.circulation(treated).prussian_blue or 0.0) > 0.04, "prussian_blue reached treated circulation")
assert((t.circulation(treated).potassium_iodide or 0.0) > 0.04, "potassium_iodide reached treated circulation")
assert((t.circulation(control).prussian_blue or 0.0) == 0.0, "control remains untreated")

t.run_seconds(145.0)

local treated_end_dose = require_dose(treated, "treated post-care dose")
local control_end_dose = require_dose(control, "control post-wait dose")
local treated_end_body = require_body(treated, "treated post-care body")
local control_end_body = require_body(control, "control post-wait body")
local treated_end_health = t.health(treated)
local control_end_health = t.health(control)

assert(
    treated_end_dose.burden_sv < 0.25,
    "treated burden clears to near zero, got " .. tostring(treated_end_dose.burden_sv)
)
assert(
    control_end_dose.burden_sv > 4.0,
    "untreated control remains above 4 Sv severe ARS, got " .. tostring(control_end_dose.burden_sv)
)
assert(
    treated_end_body.animate and treated_end_body.controllable,
    "treated twin survives animate and controllable"
)
assert(
    not has_threshold(treated_end_body, "rad_severe")
        and not has_threshold(treated_end_body, "rad_nausea"),
    "treated twin clears all acute radiation syndrome thresholds"
)
assert(not control_end_body.animate, "untreated 5.5 Sv control dies of severe ARS")
assert(
    treated_end_health.health > control_end_health.health + 100.0,
    "treated twin retains far higher health than untreated control: treated="
        .. tostring(treated_end_health.health)
        .. " control="
        .. tostring(control_end_health.health)
)
assert(#t.script_errors() == 0, "Bench 1 finishes with zero script errors")

-- ---------------------------------------------------------------------------
-- 2. BENCH 2: INTERNAL `radium` CHELATION VIA `pentetic_acid` — CONSERVED MOLE
--    TRANSFER TO OPEN WASTE VESSEL AND TO FLOOR TILE, STILL RADIOACTIVE THERE.
-- ---------------------------------------------------------------------------
local CHELATION_ROOM = [==[(
    name: "chelation ward",
    needs: ["gravity"],
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "air": (rows: [("o2", 26.1914), ("n2", 98.5295)], temperature_k: 293.15, amount: total),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [(2, 2, "player_spawn")],
            painted: [
                (1, 1, "air"), (2, 1, "air"), (3, 1, "air"), (4, 1, "air"), (5, 1, "air"),
                (1, 2, "air"), (2, 2, "air"), (3, 2, "air"), (4, 2, "air"), (5, 2, "air"),
                (1, 3, "air"), (2, 3, "air"), (3, 3, "air"), (4, 3, "air"), (5, 3, "air"),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

local function start_chelation(patient: number): number
    sip_from_vessel(patient, "bottle", {
        { substance = "radium", moles = 0.004, phase = "solid" },
        { substance = "water", moles = 0.046, phase = "liquid" },
    })
    t.drop(patient)
    t.run_ticks(1)

    local swallowed = t.circulation(patient).radium or 0.0
    assert_near(swallowed, 0.004, 1e-4, "patient swallowed 0.004 mol radium into circulation")

    sip_from_vessel(patient, "bottle", {
        { substance = "pentetic_acid", moles = 0.06, phase = "liquid" },
    })
    t.drop(patient)
    t.run_ticks(1)
    return swallowed
end

-- 2a. Chelation into a held open waste beaker.
t.world(CHELATION_ROOM, 0, "free_build")
local pat_vessel = t.join()
t.run_ticks(2)
local ra_in_blood_0 = start_chelation(pat_vessel)

-- Hold an empty open beaker as the waste receptacle (sealed bottles are ignored).
local waste_beaker = t.give(pat_vessel, "beaker")
t.run_ticks(1)
local waste_init = t.contents(waste_beaker)
assert((if waste_init ~= nil then (waste_init.radium or 0.0) else 0.0) == 0.0, "waste beaker starts clean")

t.run_seconds(12.0)

local ra_in_blood_1 = t.circulation(pat_vessel).radium or 0.0
local waste_contents = assert(t.contents(waste_beaker), "waste beaker contents readable")
local ra_in_waste = waste_contents.radium or 0.0
assert(ra_in_blood_1 < 1e-6, "pentetic_acid clears radium out of circulation, left=" .. tostring(ra_in_blood_1))
assert_near(
    ra_in_blood_1 + ra_in_waste,
    ra_in_blood_0,
    1e-5,
    "chelation into waste beaker conserves exact radium moles"
)

-- Set the waste beaker down at (2, 2), step away to (4, 2), and confirm it stays radioactive.
t.drop(pat_vessel)
t.run_ticks(1)
t.move(pat_vessel, "east")
t.run_seconds(0.5)
t.move(pat_vessel, "east")
t.run_seconds(0.5)
t.radiation_step_pass(1.0)

local waste_rad = assert(t.radiation_read(waste_beaker), "waste beaker radiation reading exists")
assert(
    waste_rad.rate_sv_s > 0.0 and waste_rad.rate_gy_s > 0.0,
    "excreted radium stays radioactive inside the waste beaker: sv/s=" .. tostring(waste_rad.rate_sv_s)
)
local tile_near_waste = assert(t.radiation_read({ x = 3, y = 2 }), "adjacent tile reading exists")
assert(
    tile_near_waste.rate_gy_s > 1e-6,
    "excreted radium in waste beaker radiates measurable gamma at 1 m: " .. tostring(tile_near_waste.rate_gy_s)
)
assert(#t.script_errors() == 0, "Bench 2a (waste beaker chelation) has zero script errors")

-- 2b. Chelation onto the floor tile when no open vessel is present.
t.world(CHELATION_ROOM, 0, "free_build")
local pat_floor = t.join()
t.run_ticks(2)

local floor_ra_0 = start_chelation(pat_floor)

t.run_seconds(12.0)

local floor_ra_blood = t.circulation(pat_floor).radium or 0.0
local floor_solids = t.room_solid(2, 2)
local floor_ra_tile = if floor_solids ~= nil then (floor_solids.radium or 0.0) else 0.0
assert(floor_ra_blood < 1e-6, "pentetic_acid clears radium from circulation onto deck")
assert_near(
    floor_ra_blood + floor_ra_tile,
    floor_ra_0,
    1e-5,
    "floor chelation conserves exact radium moles on tile (2, 2)"
)

t.move(pat_floor, "east")
t.run_seconds(0.5)
t.move(pat_floor, "east")
t.run_seconds(0.5)
t.radiation_step_pass(1.0)

local floor_rad = assert(t.radiation_read({ x = 2, y = 2 }), "floor tile radiation reading exists")
local floor_adj_rad = assert(t.radiation_read({ x = 3, y = 2 }), "adjacent floor reading exists")
assert(
    floor_rad.rate_sv_s > 0.0 and floor_adj_rad.rate_gy_s > 1e-6,
    "excreted radium on floor tile remains radioactive: tile="
        .. tostring(floor_rad.rate_sv_s)
        .. " adj="
        .. tostring(floor_adj_rad.rate_gy_s)
)
assert(#t.script_errors() == 0, "Bench 2b (floor chelation) has zero script errors")

-- 2c. The adjacent beaker comes first in tile order. The one underfoot
-- wins by distance even with two newer sealed bottles in the way.
t.world(CHELATION_ROOM, 0, "free_build")
local patient = t.join()
t.run_ticks(2)
local adjacent = t.give(patient, "beaker")
t.drop(patient)
t.run_ticks(1)
t.move(patient, "east")
t.run_seconds(0.5)
assert(t.pos(patient) == 3, "patient stands one tile east of the first beaker")
local underfoot = t.give(patient, "beaker")
t.drop(patient)
t.run_ticks(1)
local swallowed = start_chelation(patient)
t.run_seconds(12.0)
assert_near(assert(t.contents(underfoot)).radium or 0, swallowed, 1e-5, "closest open beaker catches the waste")
assert((assert(t.contents(adjacent)).radium or 0) == 0, "adjacent beaker stays clean")
assert(#t.script_errors() == 0, "Bench 2c (placed beakers) has zero script errors")

-- ---------------------------------------------------------------------------
-- 3. BENCH 3: `health_analyzer` REPORTS CLEAN VS AFFECTED BODY (BURDEN + LIVE
--    RATE, SURFACE FILM, INTERNAL ISOTOPES) AND RADIOACTIVE VESSEL CONTENTS.
-- ---------------------------------------------------------------------------

-- 3a. Clean room: clean body and clean vessel produce no radiation warnings.
t.world(
    [==[(
    name: "clean analyzer clinic",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (3, 2, "player_spawn"),
            ],
            items: [
                (2, 1, "beaker.water"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)
local clean_medic = t.join()
local clean_patient = t.join()
t.run_ticks(2)

t.give(clean_medic, "health_analyzer")
t.run_ticks(1)
assert(t.hands(clean_medic).held == "health_analyzer", "medic holds health_analyzer")

t.messages(clean_medic)
t.click(clean_medic, 3, 2, t.body_target(clean_medic, clean_patient))
t.run_ticks(2)
local clean_body_msgs = t.messages(clean_medic)
assert(has_message(clean_body_msgs, "Analyzing results for"), "clean body scan emits header")
assert(has_message(clean_body_msgs, "No pathogens detected."), "clean body scan keeps pathogen suffix")
assert(
    not has_message(clean_body_msgs, "Radiation burden:")
        and not has_message(clean_body_msgs, "External surface contamination:")
        and not has_message(clean_body_msgs, "Internal radioisotopes:"),
    "clean body scan emits zero radiological warnings"
)

local water_beaker = assert(t.target_at(clean_medic, 2, 1, "beaker.water"), "water beaker visible")
t.click(clean_medic, 2, 1, water_beaker)
t.run_ticks(2)
local clean_vessel_msgs = t.messages(clean_medic)
assert(has_message(clean_vessel_msgs, "Blood volume:"), "clean vessel scan emits base vessel report")
assert(
    not has_message(clean_vessel_msgs, "Radioactive contents:")
        and not has_message(clean_vessel_msgs, "External surface contamination:"),
    "clean vessel scan emits zero radiological warnings"
)
assert(#t.script_errors() == 0, "Bench 3a (clean analyzer scans) has zero script errors")

-- 3b. Contaminated clinic: affected body (burden, surface film, internal
--     polonium) and radioactive vessel (radium beaker).
t.world(
    [==[(
    name: "radiological analyzer clinic",
    needs: ["gravity"],
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "air": (rows: [("o2", 26.1914), ("n2", 98.5295)], temperature_k: 293.15, amount: total),
        "radium_spill": (
            rows: [
                ("o2", 26.1914),
                ("n2", 98.5295),
                ("radium:solid", 0.004),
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
                "#.....#",
                "#######",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (3, 2, "player_spawn"),
            ],
            items: [
                (2, 3, "beaker"),
            ],
            painted: [
                (1, 1, "air"), (2, 1, "air"), (3, 1, "air"), (4, 1, "air"), (5, 1, "air"),
                (1, 2, "air"), (2, 2, "air"), (3, 2, "air"), (4, 2, "radium_spill"), (5, 2, "air"),
                (1, 3, "air"), (2, 3, "air"), (3, 3, "air"), (4, 3, "air"), (5, 3, "air"),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0,
    "free_build"
)
local rad_medic = t.join()
local rad_patient = t.join()
t.run_ticks(2)

t.give(rad_medic, "health_analyzer")
t.run_ticks(1)

local hot_beaker = assert(t.target_at(rad_medic, 2, 3, "beaker"), "hot beaker visible")
assert(t.charge(hot_beaker, "radium", 0.002, { phase = "solid", temperature = ROOM_TEMP_K }))
t.run_ticks(1)

-- Scan the radioactive vessel first.
t.messages(rad_medic)
t.click(rad_medic, 2, 3, hot_beaker)
t.run_ticks(2)
local hot_vessel_msgs = t.messages(rad_medic)
assert(
    has_message(hot_vessel_msgs, "Radioactive contents:") and has_message(hot_vessel_msgs, "radium"),
    "analyzer reports radium inside radioactive vessel: " .. table.concat(hot_vessel_msgs, " || ")
)

-- Contaminate patient's surface by stepping onto the radium spill and back,
-- then give internal polonium and step a pass to build live burden.
t.move(rad_patient, "east")
t.run_seconds(0.6)
t.move(rad_patient, "west")
t.run_seconds(0.6)

sip_from_vessel(rad_patient, "bottle", {
    { substance = "polonium", moles = 1e-5, phase = "solid" },
    { substance = "water", moles = 0.05, phase = "liquid" },
})
t.drop(rad_patient)
t.run_ticks(1)
assert((t.circulation(rad_patient).polonium or 0.0) > 1e-6, "polonium reached patient circulation")

t.radiation_step_pass(10.0)
t.run_ticks(2)

t.messages(rad_medic)
t.messages(rad_patient)
t.click(rad_medic, 3, 2, t.body_target(rad_medic, rad_patient))
t.run_ticks(2)

local affected_msgs = t.messages(rad_medic)
local patient_msgs = t.messages(rad_patient)
assert(
    has_message(affected_msgs, "Radiation burden:")
        and has_message(affected_msgs, "Sv")
        and has_message(affected_msgs, "live rate"),
    "analyzer reports radiation burden and live dose rate: " .. table.concat(affected_msgs, " || ")
)
assert(
    has_message(affected_msgs, "External surface contamination:")
        and has_message(affected_msgs, "radium"),
    "analyzer reports external radium surface film: " .. table.concat(affected_msgs, " || ")
)
assert(
    has_message(affected_msgs, "Internal radioisotopes:")
        and has_message(affected_msgs, "polonium"),
    "analyzer reports internal circulating polonium: " .. table.concat(affected_msgs, " || ")
)
assert(
    not has_message(patient_msgs, "Radiation burden:")
        and not has_message(patient_msgs, "Internal radioisotopes:"),
    "analyzer radiation report stays private to the scanner"
)
assert(#t.script_errors() == 0, "Bench 3b (affected analyzer scans) has zero script errors")
