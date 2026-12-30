-- Acute radiation sickness, dose-rate repair contrast, android immunity, and
-- radioactive gas inhalation checks (`content/lib/medical/radiation_sickness.luau`,
-- `content/bodies/human.luau`, `content/bodies/android.luau`, `content/lib/breathing.luau`).
--
-- Covers:
--   1. Dose-rate repair: the same 4.5 Sv total delivered over 1 minute vs
--      60 minutes produces clearly different outcomes (severe ARS with collapse,
--      hair loss, and burns vs mild nausea while standing with hair intact),
--      while both record the same ~4.5 Sv lifetime total.
--   2. All four rising Sv burden thresholds (1 / 2 / 4 / 8 Sv): prodromal
--      nausea + vomiting, weakness/collapse posture, hair loss + blistering
--      skin burns, and lethal blood/organ failure.
--   3. Zero raw Sv / Gy / numeric dose strings ever sent to the player.
--   4. Android shells opt out of `dose` and take zero radiation dose or harm.
--   5. Breathing intake (AC 3): inhaling trace `radon` and `tritium` moves them
--      into circulation and delivers internal radiation dose.

local AIR_ROOM = [==[(
    name: "radiation sickness ward",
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
                "#####",
            ],
            structures: [(2, 1, "player_spawn")],
            painted: [(1, 1, "air"), (2, 1, "air"), (3, 1, "air")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

local function pool_num(value: unknown, label: string): number
    assert(type(value) == "number", label .. ": expected number, got " .. tostring(value))
    return value
end

local function has_threshold(body: SpecBody, wanted: string): boolean
    for _, id in body.thresholds do
        if id == wanted then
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

local function assert_no_raw_dose_numbers(messages: { string }): ()
    for _, line in messages do
        assert(
            string.find(line, "%f[%a][mMuU]?[Ss]v%f[%A]") == nil,
            "player message must never disclose raw Sv units: " .. line
        )
        assert(
            string.find(line, "%f[%a][mMuU]?[Gg]y%f[%A]") == nil,
            "player message must never disclose raw Gy units: " .. line
        )
        local lower = string.lower(line)
        assert(
            string.find(lower, "sievert", 1, true) == nil
                and string.find(lower, "gray", 1, true) == nil,
            "player message must never name radiation units: " .. line
        )
        assert(
            string.find(line, "%d") == nil,
            "symptom message must describe symptoms without raw numbers: " .. line
        )
    end
end

local function has_message_matching(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(string.lower(line), needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function append_messages(player: number, out: { string }): { string }
    local batch = t.messages(player)
    for _, line in batch do
        out[#out + 1] = line
    end
    return batch
end

local function require_look(player: number, label: string): { [string]: string | { string } }
    local look = t.appearance(player)
    if look == nil then
        error(label .. ": expected appearance read")
    end
    return look
end

local function require_channel_text(
    look: { [string]: string | { string } },
    channel: string,
    label: string
): string
    local value = look[channel]
    if type(value) ~= "string" then
        error(label .. "." .. channel .. ": expected string, got " .. tostring(value))
    end
    return value
end

local function boot_haired_human(): (number, number, string)
    for seed = 0, 15 do
        t.world(AIR_ROOM, seed, "free_build")
        local player = t.join()
        t.tick()
        local look = t.appearance(player)
        if look ~= nil then
            local hair = look.hair
            if type(hair) == "string" and hair ~= "bald" then
                t.messages(player)
                return player, seed, hair
            end
        end
    end
    error("could not find a haired human across seeds 0..15")
end

-- Calibrate a 1 W gamma source at (1, 1) against the standing crewman at (2, 1).
local function calibrate_gamma_unit_rate(player: number): number
    local refusal = t.radiation_set_source({ x = 1, y = 1 }, { gamma = 1.0 })
    assert(refusal == nil, "setting 1 W calibration source failed: " .. tostring(refusal))
    t.radiation_step_pass(1e-6)
    local rate = require_dose(player, "unit calibration").rate_sv_s
    assert(rate > 1e-5, "expected measurable 1 W gamma dose rate at 1 m, got " .. tostring(rate))
    return rate
end

-- ---------------------------------------------------------------------------
-- 1. DOSE-RATE REPAIR: SAME 4.5 Sv TOTAL OVER 1 MINUTE VS 60 MINUTES.
-- ---------------------------------------------------------------------------
local TOTAL_SV = 4.5

local function run_fixed_total_exposure(duration_s: number, seed: number): (number, string)
    t.world(AIR_ROOM, seed, "free_build")
    local player = t.join()
    t.tick()
    local look = require_look(player, "initial human look")
    local initial_hair = require_channel_text(look, "hair", "initial human look")
    t.messages(player)

    local unit_rate = calibrate_gamma_unit_rate(player)
    local target_rate = TOTAL_SV / duration_s
    local refusal = t.radiation_set_source({ x = 1, y = 1 }, { gamma = target_rate / unit_rate })
    assert(refusal == nil, "setting exposure source failed: " .. tostring(refusal))
    t.radiation_step_pass(duration_s)
    t.tick()
    local off = t.radiation_set_source({ x = 1, y = 1 }, { gamma = 0.0 })
    assert(off == nil, "clearing exposure source failed: " .. tostring(off))
    return player, initial_hair
end

local _, haired_seed, _ = boot_haired_human()

-- 1a. Fast acute exposure: 4.5 Sv over 60 seconds (~98.3% burden retained -> ~4.42 Sv).
local p_fast, fast_hair0 = run_fixed_total_exposure(60.0, haired_seed)
local fast_dose = require_dose(p_fast, "fast 4.5 Sv dose")
local fast_body = require_body(p_fast, "fast 4.5 Sv body")
local fast_health = t.health(p_fast)
local fast_look = require_look(p_fast, "fast look")
local fast_msgs = t.messages(p_fast)

assert_near(fast_dose.lifetime_sv, TOTAL_SV, 0.1, "fast exposure records full 4.5 Sv lifetime")
assert(
    fast_dose.burden_sv > 4.0 and fast_dose.burden_sv < 4.5,
    "1 min exposure retains almost all burden (>4.0 Sv), got " .. tostring(fast_dose.burden_sv)
)
assert(has_threshold(fast_body, "rad_nausea"), "fast exposure crosses rad_nausea")
assert(has_threshold(fast_body, "rad_collapse"), "fast exposure crosses rad_collapse")
assert(has_threshold(fast_body, "rad_severe"), "fast exposure crosses rad_severe")
assert(not has_threshold(fast_body, "rad_lethal"), "4.5 Sv stays below 8 Sv rad_lethal")
assert(fast_hair0 ~= "bald" and fast_look.hair == "bald", "4 Sv severe ARS sheds hair")
assert(fast_body.posture == "lying", "fast 4.5 Sv exposure floors the victim")
assert(pool_num(fast_health.burn, "fast burn") >= 20.0, "fast 4.5 Sv inflicts skin burns")
assert_no_raw_dose_numbers(fast_msgs)

-- Let `mob.life` run 30 s unattended to confirm fast severe ARS keeps degrading.
t.run_seconds(30.0)
local fast_after = t.health(p_fast)
local fast_after_burn = pool_num(fast_after.burn, "fast after burn")
local fast_after_health = fast_after.health
assert(fast_after_burn > pool_num(fast_health.burn, "fast initial burn"), "severe burns worsen unattended")

-- 1b. Slow protracted exposure: same 4.5 Sv over 3600 seconds (~42.1% retained -> ~1.89 Sv).
local p_slow, slow_hair0 = run_fixed_total_exposure(3600.0, haired_seed)
local slow_dose = require_dose(p_slow, "slow 4.5 Sv dose")
local slow_body = require_body(p_slow, "slow 4.5 Sv body")
local slow_health = t.health(p_slow)
local slow_look = require_look(p_slow, "slow look")
local slow_msgs = t.messages(p_slow)

assert_near(slow_dose.lifetime_sv, TOTAL_SV, 0.1, "slow exposure records same 4.5 Sv lifetime")
assert_near(
    slow_dose.lifetime_sv,
    fast_dose.lifetime_sv,
    0.05,
    "fast and slow runs record matching lifetime totals"
)
assert(
    slow_dose.burden_sv >= 1.0 and slow_dose.burden_sv < 2.0,
    "60 min exposure repairs most burden into 1..2 Sv band, got " .. tostring(slow_dose.burden_sv)
)
assert(has_threshold(slow_body, "rad_nausea"), "slow exposure reaches only mild nausea")
assert(not has_threshold(slow_body, "rad_collapse"), "slow exposure avoids collapse threshold")
assert(not has_threshold(slow_body, "rad_severe"), "slow exposure avoids severe ARS threshold")
assert(not has_threshold(slow_body, "rad_lethal"), "slow exposure avoids lethal threshold")
assert(slow_look.hair == slow_hair0, "slow exposure keeps hair intact")
assert(slow_body.posture == "standing", "slow exposure leaves crewman standing")
assert(pool_num(slow_health.burn, "slow burn") == 0.0, "slow exposure causes zero radiation burns")
assert_no_raw_dose_numbers(slow_msgs)

t.run_seconds(30.0)
local slow_after = t.health(p_slow)
assert(slow_after.animate and slow_after.controllable, "slow exposure remains animate and controllable")
assert(pool_num(slow_after.burn, "slow after burn") == 0.0, "slow exposure still has zero burns")
assert(
    slow_after.health > fast_after_health + 40.0,
    "60 min exposure leaves much higher health than 1 min exposure: slow="
        .. tostring(slow_after.health)
        .. " fast="
        .. tostring(fast_after_health)
)

-- ---------------------------------------------------------------------------
-- 2. ALL FOUR THRESHOLDS (1 / 2 / 4 / 8 Sv) + SYMPTOMS + ZERO RAW Sv STRINGS.
-- ---------------------------------------------------------------------------
local p_stages, _, stage_hair0 = boot_haired_human()
local all_stage_msgs: { string } = {}
local stage_unit = calibrate_gamma_unit_rate(p_stages)

local function deliver_acute_sv(delta_sv: number): ()
    local refusal = t.radiation_set_source({ x = 1, y = 1 }, { gamma = delta_sv / stage_unit })
    assert(refusal == nil, "setting stage source failed: " .. tostring(refusal))
    t.radiation_step_pass(1.0)
    t.tick()
    local off = t.radiation_set_source({ x = 1, y = 1 }, { gamma = 0.0 })
    assert(off == nil, "clearing stage source failed: " .. tostring(off))
end

-- Sub-threshold (0.5 Sv): zero thresholds, zero symptoms.
deliver_acute_sv(0.5)
local sub_body = require_body(p_stages, "0.5 Sv body")
local sub_msgs = append_messages(p_stages, all_stage_msgs)
assert(not has_threshold(sub_body, "rad_nausea"), "0.5 Sv stays below 1 Sv threshold")
assert(#sub_msgs == 0, "0.5 Sv produces no sickness symptom messages")

-- Stage 1 (~1.25 Sv): nausea onset + periodic vomiting in `mob.life`.
deliver_acute_sv(0.75)
local s1_body = require_body(p_stages, "stage 1 body")
local s1_msgs = append_messages(p_stages, all_stage_msgs)
assert(has_threshold(s1_body, "rad_nausea"), "1.25 Sv crosses rad_nausea")
assert(not has_threshold(s1_body, "rad_collapse"), "1.25 Sv stays below rad_collapse")
assert(has_message_matching(s1_msgs, "nausea"), "stage 1 sends nausea symptom")
assert(pool_num(t.health(p_stages).tox, "stage 1 tox") > 0.0, "stage 1 applies mild toxin wear")
assert(pool_num(t.health(p_stages).burn, "stage 1 burn") == 0.0, "stage 1 deals zero burns")
assert(s1_body.posture == "standing", "stage 1 leaves crewman standing")

-- Advance 22 s of `mob.life` (past the 20 s vomit cadence) to prove vomiting fires.
t.run_seconds(22.0)
local vomit_msgs = append_messages(p_stages, all_stage_msgs)
assert(has_message_matching(vomit_msgs, "vomit"), "stage 1 triggers periodic vomiting")

-- Stage 2 (~2.35 Sv): weakness & knockdown collapse.
deliver_acute_sv(1.1)
local s2_body = require_body(p_stages, "stage 2 body")
local s2_msgs = append_messages(p_stages, all_stage_msgs)
assert(has_threshold(s2_body, "rad_collapse"), "2.35 Sv crosses rad_collapse")
assert(not has_threshold(s2_body, "rad_severe"), "2.35 Sv stays below rad_severe")
assert(s2_body.posture == "lying", "stage 2 knocks the victim down")
assert(has_message_matching(s2_msgs, "legs"), "stage 2 sends collapse symptom")
local s2_look = require_look(p_stages, "stage 2 look")
assert(s2_look.hair == stage_hair0, "hair stays intact before 4 Sv")

-- Stage 3 (~4.6 Sv): hair loss, skin burns, blood drain.
deliver_acute_sv(2.25)
local s3_body = require_body(p_stages, "stage 3 body")
local s3_msgs = append_messages(p_stages, all_stage_msgs)
local s3_look = require_look(p_stages, "stage 3 look")
assert(has_threshold(s3_body, "rad_severe"), "4.6 Sv crosses rad_severe")
assert(not has_threshold(s3_body, "rad_lethal"), "4.6 Sv stays below rad_lethal")
assert(s3_look.hair == "bald", "stage 3 clears hair via runtime looks")
assert(s3_look.facial_hair == "shaved", "stage 3 clears facial hair via runtime looks")
assert(has_message_matching(s3_msgs, "hair"), "stage 3 reports hair loss symptom")
assert(has_message_matching(s3_msgs, "blister"), "stage 3 reports skin burn symptom")
assert(pool_num(t.health(p_stages).burn, "stage 3 burn") >= 20.0, "stage 3 deals skin burns")
assert(s3_body.animate, "stage 3 does not kill instantaneously on crossing")

local blood_before_s3_life = t.circulation(p_stages).blood or 0.0
t.run_seconds(10.0)
append_messages(p_stages, all_stage_msgs)
local blood_after_s3_life = t.circulation(p_stages).blood or 0.0
assert(
    blood_after_s3_life < blood_before_s3_life,
    "stage 3 drains circulating blood over mob.life: before="
        .. tostring(blood_before_s3_life)
        .. " after="
        .. tostring(blood_after_s3_life)
)

-- Stage 4 (~8.8 Sv): catastrophic organ/blood failure and certain death.
deliver_acute_sv(4.2)
t.run_seconds(6.0)
local s4_body = require_body(p_stages, "stage 4 body")
append_messages(p_stages, all_stage_msgs)
assert(has_threshold(s4_body, "rad_lethal"), "8.8 Sv crosses rad_lethal")
assert(not s4_body.animate, "8+ Sv lethal ARS kills the human body")
assert(
    has_threshold(s4_body, "dead") or has_threshold(s4_body, "undone"),
    "dead or undone threshold latched at lethal dose"
)
assert(
    (t.circulation(p_stages).blood or 0.0) < 10.0,
    "lethal stage causes severe blood loss"
)
assert(has_message_matching(all_stage_msgs, "organ failure"), "stage 4 sends lethal failure symptom")
assert(#all_stage_msgs >= 5, "expected multiple symptom lines across all four stages")
assert_no_raw_dose_numbers(all_stage_msgs)

-- ---------------------------------------------------------------------------
-- 3. ANDROID OPTS OUT OF `dose` AND TAKES ZERO RADIATION DOSE OR HARM.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "android radiation opt-out room",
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
                "######",
                "#....#",
                "######",
            ],
            structures: [(4, 1, "player_spawn")],
            mobs: [(2, 1, "android_shell")],
            painted: [(1, 1, "air"), (2, 1, "air"), (3, 1, "air"), (4, 1, "air")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==],
    0,
    "free_build"
)
t.join()
t.tick()

local bot_refusal = t.radiation_set_source({ x = 1, y = 1 }, { gamma = 50000.0 })
assert(bot_refusal == nil, "setting intense gamma source beside android failed: " .. tostring(bot_refusal))
t.radiation_step_pass(10.0)
t.run_seconds(4.0)

local field_at_bot = t.radiation_read({ x = 2, y = 1 })
if field_at_bot == nil then
    error("expected field reading at android tile")
end
assert(field_at_bot.rate_gy_s > 1.0, "android tile sits in a lethal gamma field")

local bots = t.bodies_at(2, 1)
assert(#bots == 1, "expected android shell at (2, 1)")
local bot = bots[1]
assert(bot.plan == "android_shell", "expected android_shell plan, got " .. bot.plan)
assert(t.radiation_body_dose(bot.id) == nil, "android opts out of body dose completely")
assert(bot.animate and bot.health == bot.max_health, "android suffers zero radiation harm")

-- ---------------------------------------------------------------------------
-- 4. BREATHING INTAKE (AC 3): INHALING `radon` AND `tritium` DELIVERS INTERNAL DOSE.
-- ---------------------------------------------------------------------------
local function test_inhaled_gas(
    substance: string,
    moles: number,
    run_s: number
): (number, SpecRadiationBodyDose)
    local ron = "("
        .. 'name: "inhale ' .. substance .. '",'
        .. 'legend: { '
        .. "'.': (composition: (components: [(component: \"station_base\"), (component: \"floor_tiles\")])), "
        .. "'#': (composition: (components: [(component: \"station_base\"), (component: \"wall\")])), "
        .. "},"
        .. "blends: {"
        .. '"contaminated": (rows: [("o2", 26.1914), ("n2", 98.5295), ("'
        .. substance
        .. '", '
        .. tostring(moles)
        .. ")], temperature_k: 293.15, amount: total),"
        .. "},"
        .. "levels: [("
        .. 'rows: ["###", "#.#", "###"],'
        .. 'structures: [(1, 1, "player_spawn")],'
        .. 'painted: [(1, 1, "contaminated")],'
        .. ")],"
        .. 'roof: ["...", "...", "..."],'
        .. ")"
    t.world(ron, 0, "free_build")
    local breather = t.join()
    t.tick()
    t.run_seconds(run_s)
    t.radiation_step_pass(1.0)
    local circ = t.circulation(breather)
    local internal_mol = (circ[substance] or 0.0)
        + (if substance == "radon" then (circ.polonium or 0.0) else 0.0)
    return internal_mol, require_dose(breather, "inhaled " .. substance .. " dose")
end

local rn_mol, rn_dose = test_inhaled_gas("radon", 6e-6, 9.5)
assert(rn_mol > 0.0, "breathing radon transfers alpha isotope into circulation")
assert(
    rn_dose.rate_sv_s > 1e-3 and rn_dose.burden_sv > 1e-3,
    "inhaled radon delivers substantial internal alpha Sv dose: rate="
        .. tostring(rn_dose.rate_sv_s)
        .. " burden="
        .. tostring(rn_dose.burden_sv)
)

local t2_mol, t2_dose = test_inhaled_gas("tritium", 2.0, 17.0)
assert(t2_mol > 0.0, "breathing tritium transfers beta isotope into circulation")
assert(
    t2_dose.rate_sv_s > 1e-6 and t2_dose.burden_sv > 1e-6,
    "inhaled tritium delivers measurable internal beta Sv dose: rate="
        .. tostring(t2_dose.rate_sv_s)
        .. " burden="
        .. tostring(t2_dose.burden_sv)
)
