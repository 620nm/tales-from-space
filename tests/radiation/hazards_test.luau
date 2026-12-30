-- Radiation hazards spec (P136.25):
--   1. `tritium_fire`: burning `2 T2 + O2 -> 2 T2O` leaves physically
--      radioactive `tritiated_water` after the fire extinguishes, and a 10x
--      larger tritium fire delivers proportionally (~10x) larger gamma dose.
--   2. `plasma_fire_supersaturated`: prompt combustion gamma scales
--      proportionally with plasma moles reacted during supersaturated burns.
--   3. `rad_grenade`: fixed 5 s fuse; detonates into an acute unshielded
--      gamma + fast-neutron burst sharply attenuated by steel and lead walls.
--   4. `hidden_emitter`: stays disguised while inactive or active, slowly
--      doses nearby crew, appears in receiver `contributors` blame rows,
--      records server-only planter attribution readable via staff action
--      `lunatic/tfs:inspect_emitter` without leaking to ordinary players,
--      and stops emitting cleanly when disabled with a `screwdriver`.

local function require_read(target: SpecRadiationTarget, label: string): SpecRadiationRead
    local reading = t.radiation_read(target)
    if reading == nil then
        error(label .. ": expected radiation reading, got nil")
    end
    return reading
end

local function require_dose(player: number, label: string): SpecRadiationBodyDose
    local dose = t.radiation_body_dose(player)
    if dose == nil then
        error(label .. ": expected body dose reading, got nil")
    end
    return dose
end

local function kind_sv_s(reading: SpecRadiationRead, kind: string): number
    local entry = reading.by_kind[kind]
    if entry == nil then
        return 0.0
    end
    return entry.rate_sv_s
end

local function has_substring(lines: { string }, needle: string): boolean
    local lowered = string.lower(needle)
    for _, line in lines do
        if string.find(string.lower(line), lowered, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function has_examine_substring(sheet: SpecExamine?, needle: string): boolean
    if sheet == nil then
        return false
    end
    local lowered = string.lower(needle)
    if string.find(string.lower(sheet.title), lowered, 1, true) ~= nil then
        return true
    end
    for _, line in sheet.lines do
        if string.find(string.lower(line), lowered, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function has_sound(sounds: { string }, wanted: string): boolean
    for _, sound in sounds do
        if sound == wanted then
            return true
        end
    end
    return false
end

local function has_ignition_rule(needle: string): boolean
    for _, row in t.ledger_rows("IgnitionAt") do
        if type(row.rule) == "string" and string.find(row.rule, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function has_threshold(player: number, wanted: string): boolean
    local body = t.body(player)
    if body == nil then
        return false
    end
    for _, id in body.thresholds do
        if id == wanted then
            return true
        end
    end
    return false
end

local function chamber_gas(x: number, y: number, substance: string): number
    local gas = t.room_gas(x, y)
    if gas == nil then
        return 0.0
    end
    return gas[substance] or 0.0
end

local function chamber_liquid(x: number, y: number, substance: string): number
    local liq = t.room_liquid(x, y)
    if liq == nil then
        return 0.0
    end
    return liq[substance] or 0.0
end

local function build_fire_chamber_map(fuel_blend_rows: string, temp_k: number): string
    return [==[(
    name: "radiation fire chamber",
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
            structures: [
                (2, 1, "window", { "dir": "west" }),
                (3, 1, "player_spawn"),
            ],
            painted: [
                (1, 1, "hot_chamber"),
                (2, 1, "room_air"),
                (3, 1, "room_air"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
    blends: {
        "hot_chamber": (
            rows: []==] .. fuel_blend_rows .. [==[],
            temperature_k: ]==] .. string.format("%.2f", temp_k) .. [==[,
            amount: total,
        ),
        "room_air": (
            rows: [("o2", 26.1914), ("n2", 98.5295)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
)]==]
end

-- ---------------------------------------------------------------------------
-- 1. TRITIUM FIRE: RADIOACTIVE T2O PRODUCT + PROPORTIONAL GAMMA DOSE SCALING.
-- ---------------------------------------------------------------------------
type TritiumFireResult = {
    bystander_sv: number,
    tritiated_water_mol: number,
    post_fire_beta_sv_s: number,
}

local function run_tritium_fire_bench(tritium_mol: number): TritiumFireResult
    local rows = string.format(
        '("tritium:gas", %.4f), ("o2:gas", 26.2000), ("n2:gas", 98.5000)',
        tritium_mol
    )
    t.world(build_fire_chamber_map(rows, 500.0), 0, "free_build")
    t.set_round_flag("lunatic/tfs:breathing", false)
    local bystander = t.join()
    t.run_seconds(30.0)

    assert(has_ignition_rule("tritium_fire"), "tritium_fire must ignite above 373.15 K")
    assert(#t.ledger_rows("ExtinguishedAt") >= 1, "tritium_fire extinguishes once fuel is spent")
    assert(#t.ledger_rows("RadiationPulse") >= 1, "tritium_fire emits prompt radiation pulses")

    local remaining_t2 = chamber_gas(1, 1, "tritium")
    local t2o_mol = chamber_gas(1, 1, "tritiated_water") + chamber_liquid(1, 1, "tritiated_water")
    local burned = tritium_mol - remaining_t2
    assert(
        remaining_t2 < 0.015,
        "tritium burns down below its 0.01 mol gate, left=" .. tostring(remaining_t2)
    )
    assert(
        math.abs(t2o_mol - burned) < 0.02,
        "2 T2 + O2 -> 2 T2O conserves moles: t2o=" .. tostring(t2o_mol) .. " burned=" .. tostring(burned)
    )

    -- Step a radiation pass AFTER extinguishment: produced T2O stays radioactive.
    t.radiation_step_pass(1.0)
    local chamber_read = require_read({ x = 1, y = 1 }, "post-fire tritiated water tile")
    local post_beta_sv_s = kind_sv_s(chamber_read, "beta")
    -- Residual < 0.01 mol tritium contributes < 6.2e-5 Sv/s at 0.5 m; 0.49 mol T2O
    -- contributes ~3.0e-3 Sv/s (nearly 50x higher).
    assert(
        post_beta_sv_s > 0.001,
        "produced tritiated_water remains physically beta-radioactive after fire stops: "
            .. tostring(post_beta_sv_s)
    )

    local dose = require_dose(bystander, "tritium fire bystander")
    assert(#t.script_errors() == 0, "tritium fire bench finishes with zero script errors")
    return {
        bystander_sv = dose.lifetime_sv,
        tritiated_water_mol = t2o_mol,
        post_fire_beta_sv_s = post_beta_sv_s,
    }
end

local small_trit = run_tritium_fire_bench(0.5)
local large_trit = run_tritium_fire_bench(5.0)

assert(
    small_trit.bystander_sv > 0.005,
    "0.5 mol tritium fire delivers measurable bystander dose, got " .. tostring(small_trit.bystander_sv)
)
local trit_dose_ratio = large_trit.bystander_sv / small_trit.bystander_sv
assert(
    trit_dose_ratio > 7.5 and trit_dose_ratio < 13.5,
    "10x larger tritium fire must deliver ~10x larger dose: small="
        .. tostring(small_trit.bystander_sv)
        .. " large="
        .. tostring(large_trit.bystander_sv)
        .. " ratio="
        .. tostring(trit_dose_ratio)
)
assert(
    large_trit.post_fire_beta_sv_s > small_trit.post_fire_beta_sv_s * 7.0,
    "10x more tritiated_water yields proportionally higher post-fire residual beta field"
)

-- ---------------------------------------------------------------------------
-- 2. SUPERSATURATED PLASMA FIRE: DOSE SCALES WITH PLASMA MOLES BURNED.
-- ---------------------------------------------------------------------------
local function run_supersat_bench(plasma_mol: number, o2_mol: number, n2_mol: number): number
    local rows = string.format(
        '("plasma:gas", %.4f), ("o2:gas", %.4f), ("n2:gas", %.4f)',
        plasma_mol,
        o2_mol,
        n2_mol
    )
    t.world(build_fire_chamber_map(rows, 1650.0), 0, "free_build")
    t.set_round_flag("lunatic/tfs:breathing", false)
    local bystander = t.join()
    t.run_seconds(20.0)

    assert(
        has_ignition_rule("plasma_fire_supersaturated"),
        "supersaturated O2:plasma >= 96 mix must ignite plasma_fire_supersaturated"
    )
    assert(#t.ledger_rows("RadiationPulse") >= 1, "supersaturated plasma fire emits gamma pulses")

    local remaining_plasma = chamber_gas(1, 1, "plasma")
    local burned_plasma = plasma_mol - remaining_plasma
    local tritium_family = chamber_gas(1, 1, "tritium")
        + chamber_gas(1, 1, "tritiated_water")
        + chamber_liquid(1, 1, "tritiated_water")
    assert(
        burned_plasma > plasma_mol * 0.80,
        "most supersaturated plasma must burn: burned=" .. tostring(burned_plasma)
    )
    assert(
        tritium_family > burned_plasma * 0.80,
        "supersaturated burn produces tritium/T2O family matching reacted plasma: "
            .. tostring(tritium_family)
    )

    local dose = require_dose(bystander, "supersaturated plasma bystander")
    assert(#t.script_errors() == 0, "supersaturated plasma bench finishes with zero script errors")
    return dose.lifetime_sv
end

local small_ps_sv = run_supersat_bench(0.2, 40.0, 80.0)
local large_ps_sv = run_supersat_bench(1.0, 120.0, 40.0)

assert(
    small_ps_sv > 0.005,
    "0.2 mol supersaturated plasma fire delivers measurable bystander dose, got " .. tostring(small_ps_sv)
)
local ps_ratio = large_ps_sv / small_ps_sv
assert(
    ps_ratio > 3.8 and ps_ratio < 7.0,
    "5x larger supersaturated plasma fire must scale dose proportionally: small="
        .. tostring(small_ps_sv)
        .. " large="
        .. tostring(large_ps_sv)
        .. " ratio="
        .. tostring(ps_ratio)
)

-- ---------------------------------------------------------------------------
-- 3. RADIOLOGICAL GRENADE: 5 S FUSE, ACUTE UNSHIELDED DOSE, WALL ATTENUATION.
-- ---------------------------------------------------------------------------
local RAD_GRENADE_MAP = [==[(
    name: "rad grenade shielding range",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'W': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'L': (composition: (components: [(component: "station_base"), (component: "lead_wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#.......#",
                "#.......#",
                "#..W.L..#",
                "#.......#",
                "#########",
            ],
            structures: [
                (4, 4, "player_spawn"),
                (4, 2, "player_spawn"),
                (2, 4, "player_spawn"),
                (6, 4, "player_spawn"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

t.world(RAD_GRENADE_MAP, 0, "free_build")
t.set_round_flag("lunatic/tfs:breathing", false)

local g_players = { t.join(), t.join(), t.join(), t.join() }
t.run_ticks(2)

local armer: number? = nil
local v_open: number? = nil
local v_steel: number? = nil
local v_lead: number? = nil
for _, p in g_players do
    local px, py = t.pos(p)
    if px == 4 and py == 4 then
        armer = p
    elseif px == 4 and py == 2 then
        v_open = p
    elseif px == 2 and py == 4 then
        v_steel = p
    elseif px == 6 and py == 4 then
        v_lead = p
    end
end
assert(
    armer ~= nil and v_open ~= nil and v_steel ~= nil and v_lead ~= nil,
    "all four grenade range positions must be occupied"
)
local armer_id = armer :: number
local open_id = v_open :: number
local steel_id = v_steel :: number
local lead_id = v_lead :: number

t.give(armer_id, "rad_grenade")
t.tick()
t.messages(armer_id)
t.sounds(armer_id)

t.use_self(armer_id)
t.tick()
assert(
    has_substring(t.messages(armer_id), "prime the radiological grenade"),
    "priming rad_grenade reports five-second fuse"
)
assert(has_sound(t.sounds(armer_id), "grenade_arm"), "priming rad_grenade plays grenade_arm")

-- A second pin-pull is refused.
t.use_self(armer_id)
t.tick()
assert(
    has_substring(t.messages(armer_id), "already primed"),
    "second self-use refuses an already-primed rad_grenade"
)

t.drop(armer_id)
t.tick()
local dropped_grenade = assert(t.item_at(4, 4, "rad_grenade"), "rad_grenade lies on (4, 4)")
assert(dropped_grenade.state == "armed", "dropped rad_grenade shows armed state")

-- At 4 s the 5 s fuse is still burning.
t.run_seconds(4.0)
assert(t.item_at(4, 4, "rad_grenade") ~= nil, "rad_grenade must not detonate before 5 s")
assert(require_dose(open_id, "pre-detonation open").lifetime_sv == 0.0, "no dose before detonation")

-- Past 5 s the grenade detonates once and despawns.
t.sounds(open_id)
t.run_seconds(2.0)
assert(t.item_at(4, 4, "rad_grenade") == nil, "rad_grenade despawns on detonation")
assert(has_sound(t.sounds(open_id), "explosion"), "nearby crew hears rad_grenade detonation")
assert(#t.ledger_rows("RadiationPulse") == 1, "rad_grenade records one RadiationPulse row")

local armer_dose = require_dose(armer_id, "rad_grenade ground zero")
local open_dose = require_dose(open_id, "rad_grenade 2 m unshielded")
local steel_dose = require_dose(steel_id, "rad_grenade 2 m steel wall")
local lead_dose = require_dose(lead_id, "rad_grenade 2 m lead wall")

assert(
    open_dose.burden_sv >= 1.0,
    "unshielded crew at 2 m takes acute ARS dose (>= 1.0 Sv), got " .. tostring(open_dose.burden_sv)
)
assert(
    has_threshold(open_id, "rad_nausea"),
    "unshielded 2 m victim crosses ARS nausea threshold"
)
assert(
    armer_dose.burden_sv > open_dose.burden_sv,
    "ground-zero armer takes higher dose than 2 m bystander"
)
assert(
    steel_dose.burden_sv > 0.0 and steel_dose.burden_sv < open_dose.burden_sv * 0.55,
    "steel wall sharply attenuates rad_grenade burst: steel="
        .. tostring(steel_dose.burden_sv)
        .. " open="
        .. tostring(open_dose.burden_sv)
)
assert(
    lead_dose.burden_sv > 0.0
        and lead_dose.burden_sv < steel_dose.burden_sv * 0.50
        and lead_dose.burden_sv < open_dose.burden_sv * 0.20,
    "lead wall attenuates rad_grenade far harder than steel: lead="
        .. tostring(lead_dose.burden_sv)
        .. " steel="
        .. tostring(steel_dose.burden_sv)
        .. " open="
        .. tostring(open_dose.burden_sv)
)
assert(#t.script_errors() == 0, "rad_grenade bench finishes with zero script errors")

-- ---------------------------------------------------------------------------
-- 4. HIDDEN EMITTER: DISGUISE, BLAME ROW, STAFF ATTRIBUTION, SCREWDRIVER STOP.
-- ---------------------------------------------------------------------------
local HIDDEN_EMITTER_MAP = [==[(
    name: "hidden emitter room",
    needs: ["gravity"],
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
                "######",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (3, 1, "player_spawn"),
                (2, 2, "player_spawn"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==]

t.world(HIDDEN_EMITTER_MAP, 0, "free_build")
t.set_round_flag("lunatic/tfs:breathing", false)

local saboteur = t.join()
local victim = t.join()
local staff_tech = t.join()
t.run_ticks(3)

local sx, sy = t.pos(saboteur)
local saboteur_body_id = t.body_id(saboteur)
local saboteur_name = ""
for _, row in t.bodies_at(sx, sy) do
    if row.id == saboteur_body_id then
        saboteur_name = row.name
        break
    end
end
assert(saboteur_name ~= "", "saboteur has a concrete character name")

local emitter_id = t.give(saboteur, "hidden_emitter")
t.tick()

-- Inactive emitter emits nothing and examines as an innocuous maintenance relay.
t.radiation_step_pass(1.0)
assert(
    require_read(victim, "inactive emitter victim").rate_sv_s == 0.0,
    "idle hidden_emitter emits zero radiation"
)
local idle_examine = t.examine_held(saboteur)
assert(
    has_examine_substring(idle_examine, "telemetry relay"),
    "idle hidden_emitter examine stays disguised"
)
assert(
    not has_examine_substring(idle_examine, "radioisotope")
        and not has_examine_substring(idle_examine, "emitter")
        and not has_examine_substring(idle_examine, saboteur_name),
    "idle hidden_emitter never leaks emitter nature or planter"
)

-- Activate in hand, drop onto the floor, and step off the tile so the dropped
-- housing sits unobstructed in view of nearby crew.
t.use_self(saboteur)
t.tick()
t.drop(saboteur)
t.tick()
local clear_dir: "east" | "west" = if sx == 3 and sy == 1 then "east" else "west"
t.move(saboteur, clear_dir)
t.run_seconds(0.6)
local nsx, nsy = t.pos(saboteur)
assert(nsx ~= sx or nsy ~= sy, "saboteur steps clear of the planted emitter tile")

local active_item = assert(t.item_at(sx, sy, "hidden_emitter"), "active hidden_emitter lies on floor")
assert(active_item.state == "active", "activated hidden_emitter enters active state")

-- Ordinary examine while active remains completely disguised and never leaks planter.
local active_target = assert(t.target_at(victim, sx, sy, "hidden_emitter"), "victim sees hidden_emitter")
local active_examine = t.examine(victim, sx, sy, active_target)
assert(
    has_examine_substring(active_examine, "telemetry relay"),
    "active hidden_emitter examine stays disguised"
)
assert(
    not has_examine_substring(active_examine, "radioisotope")
        and not has_examine_substring(active_examine, "emitter")
        and not has_examine_substring(active_examine, saboteur_name),
    "active hidden_emitter never leaks emitter nature or planter to ordinary players"
)

-- Let it dose nearby crew over 3 s and verify contributors blame row.
t.run_seconds(3.0)
local victim_read = require_read(victim, "active emitter victim read")
assert(
    victim_read.rate_sv_s > 0.002 and victim_read.rate_sv_s < 0.05,
    "active hidden_emitter slowly doses nearby crew, got " .. tostring(victim_read.rate_sv_s)
)
local blamed_emitter = false
for _, contrib in victim_read.contributors do
    if contrib.source == emitter_id and contrib.kind == "gamma" and contrib.rate_sv_s > 0.0 then
        blamed_emitter = true
        break
    end
end
assert(blamed_emitter, "hidden_emitter must appear in victim radiation contributors blame row")

local victim_dose_active = require_dose(victim, "victim after 3 s near active emitter")
assert(
    victim_dose_active.burden_sv > 0.005 and victim_dose_active.lifetime_sv > 0.005,
    "nearby crew accrues real dose from active hidden_emitter, got "
        .. tostring(victim_dose_active.burden_sv)
)

-- Server-only planter field + staff action attribute exact planter privately.
local planter_field = t.field(emitter_id, "lunatic/tfs:emitter_planter") :: {
    name: string,
    account: string,
    body: string,
    tick: number,
}
assert(
    type(planter_field) == "table" and planter_field.name == saboteur_name and planter_field.tick > 0,
    "server-only emitter_planter field must record exact planter name and tick"
)

t.messages(staff_tech)
t.messages(victim)
local staff_recipient = string.format("%.0f", t.body_id(staff_tech))
local inspect_ok = t.staff_action(staff_tech, "lunatic/tfs:inspect_emitter", {
    target = emitter_id,
    args = { recipient = staff_recipient },
})
assert(
    inspect_ok.ok,
    "staff inspect_emitter must succeed on hidden_emitter: refused=" .. tostring(inspect_ok.refused)
)
local staff_msgs = t.messages(staff_tech)
assert(
    has_substring(staff_msgs, saboteur_name) and has_substring(staff_msgs, "active"),
    "staff inspect_emitter reports planter name and active state to operator"
)
assert(
    not has_substring(t.messages(victim), saboteur_name),
    "staff inspect_emitter never leaks planter attribution to bystanders"
)

local inspect_wrong = t.staff_action(staff_tech, "lunatic/tfs:inspect_emitter", {
    target = t.body_id(victim),
})
assert(not inspect_wrong.ok, "staff inspect_emitter refuses non-emitter targets")

-- Disabling with a screwdriver exposes the housing and stops emission cleanly.
t.give(staff_tech, "screwdriver")
t.tick()
t.messages(staff_tech)
t.click(staff_tech, sx, sy, (assert(t.target_at(staff_tech, sx, sy, "hidden_emitter"))))
t.tick()

assert(
    has_substring(t.messages(staff_tech), "disabling"),
    "screwdriver click reports exposing and disabling the hidden emitter"
)
local exposed_item = assert(t.item_at(sx, sy, "hidden_emitter"), "disabled emitter remains on floor")
assert(exposed_item.state == "exposed", "screwdriver switches hidden_emitter to exposed state")

local exposed_target = assert(t.target_at(victim, sx, sy, "hidden_emitter"), "victim sees exposed emitter")
local exposed_examine = t.examine(victim, sx, sy, exposed_target)
assert(
    has_examine_substring(exposed_examine, "radioisotope")
        and has_examine_substring(exposed_examine, "disabled"),
    "exposed hidden_emitter examine reveals disabled radioisotope core"
)
assert(
    not has_examine_substring(exposed_examine, saboteur_name),
    "exposed hidden_emitter examine still never leaks planter identity"
)

-- Emission drops cleanly to zero and victim accrues no further dose.
t.radiation_step_pass(1.0)
local victim_after_stop = require_read(victim, "victim after disabling emitter")
assert(
    victim_after_stop.rate_sv_s == 0.0 and #victim_after_stop.contributors == 0,
    "disabling hidden_emitter stops emission and clears contributor blame"
)
local lifetime_at_stop = require_dose(victim, "victim lifetime right after disable").lifetime_sv
t.run_seconds(2.0)
local lifetime_later = require_dose(victim, "victim lifetime 2 s after disable").lifetime_sv
assert(
    math.abs(lifetime_later - lifetime_at_stop) < 1e-12,
    "disabled hidden_emitter delivers zero further dose"
)

-- Staff attribution survives disabling, and an exposed emitter refuses reactivation.
t.messages(staff_tech)
local inspect_exposed = t.staff_action(staff_tech, "lunatic/tfs:inspect_emitter", {
    target = emitter_id,
    args = { recipient = staff_recipient },
})
assert(inspect_exposed.ok, "staff inspect_emitter still works after disabling")
local post_staff_msgs = t.messages(staff_tech)
assert(
    has_substring(post_staff_msgs, saboteur_name) and has_substring(post_staff_msgs, "exposed"),
    "staff inspect_emitter retains planter name after emitter is exposed"
)

t.drop(staff_tech)
t.tick()
t.click(staff_tech, sx, sy, (assert(t.target_at(staff_tech, sx, sy, "hidden_emitter"))))
t.tick()
t.messages(staff_tech)
t.use_self(staff_tech)
t.tick()
assert(
    has_substring(t.messages(staff_tech), "disabled"),
    "exposed hidden_emitter refuses reactivation"
)
t.radiation_step_pass(1.0)
assert(
    require_read(victim, "victim after reactivation refusal").rate_sv_s == 0.0,
    "reactivation attempt on exposed hidden_emitter leaves emission at zero"
)
assert(#t.script_errors() == 0, "hidden_emitter bench finishes with zero script errors")
