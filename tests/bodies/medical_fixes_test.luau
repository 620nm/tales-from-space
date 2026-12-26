local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local ui_controls = require("@helpers/ui_controls")

-- Focused regressions for non-surgery medical fixes:
--   1. Incompatible blood sipped from a beaker or swallowed as a pill deals
--      transfusion toxin (0.5 * moved).
--   2. Feeding a pill to another crewman takes 3 s, transfers contents, and
--      consumes the pill.
--   3. Damaged lungs in normal 101.3 kPa air do not trigger vacuum damage.
--   4. Chem packager cancel leaves zero blank pills and busy lock refuses a
--      concurrent package click.
--   5. Libital scales with ev.amount and wears liver; salglu restores blood
--      at tg's 0.00625 mol per 2 s pass.
--   6. Health analyzer reports abnormal organ failure/arrest (even alongside
--      heart damage), works on bloodless androids, and uses entity reach.
--   7. IV drip refuses android_shell, spray_bottle.cleaner, and deconstruction
--      if the wrench drops.
--   8. Unconscious / unconscious_clear toggle controllable state and body
--      label without emitting spurious wake-up lines.
--   9. Low plasma (0.5 kPa) deals < 10 tox; mixed blood+water deals
--      proportional toxin; 0-blood receiver keeps identity and reacts;
--      feeding a pill to android_shell leaves the pill intact with no refusals.

local function said(who: number, needle: string): boolean
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end

local function walk(actor: number, tx: number, ty: number, why: string?): ()
    for _ = 1, 16 do
        local ax, ay = t.pos(actor)
        if ax == tx and ay == ty then
            return
        end
        if ax ~= tx then
            t.move(actor, if tx > ax then "east" else "west")
        elseif ay ~= ty then
            t.move(actor, if ty > ay then "south" else "north")
        end
        t.run_ticks(5)
    end
    local fx, fy = t.pos(actor)
    local occ = t.bodies_at(tx, ty)
    local occ_name = if occ[1] ~= nil then occ[1].name else "none"
    local b = t.body(actor)
    assert(
        fx == tx and fy == ty,
        (why or "walk")
            .. ": walked to "
            .. tx
            .. ","
            .. ty
            .. " got "
            .. fx
            .. ","
            .. fy
            .. " occ="
            .. occ_name
            .. " ctrl="
            .. tostring(b and b.controllable)
    )
end

local function oxy_of(who: number): number
    return ui_controls.number(t.health(who).oxy)
end

local COMPATIBLE_DONORS: { [number]: { [number]: boolean } } = {
    [0] = { [0] = true },
    [1] = { [0] = true, [1] = true },
    [2] = { [0] = true, [2] = true },
    [3] = { [0] = true, [1] = true, [2] = true, [3] = true },
    [4] = { [0] = true, [4] = true },
    [5] = { [0] = true, [1] = true, [4] = true, [5] = true },
    [6] = { [0] = true, [2] = true, [4] = true, [6] = true },
    [7] = { [0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true },
}

local function blood_type_of(viewer: number, subject: number): number
    for _, rider in t.riders(t.body_target(viewer, subject)) or {} do
        if rider.id == "blood_identity" and typeof(rider.fields.type) == "number" then
            return rider.fields.type
        end
    end
    return -1
end

-- ---- 1 & 2. Blood sip/pill transfusion toxin & feeding a pill ------------
local BLOOD_ARENA = [==[(
    name: "blood sip and pill ward",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: [ "######", "#....#", "#....#", "#....#", "#....#", "######" ],
        structures: [
            (1, 1, "player_spawn", { "jobs": "medic" }),
            (2, 1, "player_spawn", { "jobs": "assistant" }),
            (3, 1, "player_spawn", { "jobs": "engineer" }),
        ],
        items: [
            (1, 4, "beaker"),
            (2, 4, "syringe"),
            (3, 4, "pill"),
            (4, 4, "beaker"),
            (4, 3, "pill"),
        ],
        mobs: [
            (4, 1, "android_shell"),
        ],
    )],
    roof: [ "......", "......", "......", "......", "......", "......" ],
)]==]

t.world(BLOOD_ARENA, 3)
local crew_a = t.join("medic")
local crew_b = t.join("assistant")
local crew_c = t.join("engineer")
t.run_ticks(3)

-- Pick an incompatible donor/receiver pair; bystander stays at y = 1.
local crew = { crew_a, crew_b, crew_c }
local donor: number? = nil
local receiver: number? = nil
for i = 1, #crew do
    local d = crew[i]
    local dt = blood_type_of(crew_a, d)
    for j = 1, #crew do
        if i ~= j then
            local r = crew[j]
            local rt = blood_type_of(crew_a, r)
            local compat = COMPATIBLE_DONORS[rt]
            if dt >= 0 and rt >= 0 and compat ~= nil and not compat[dt] then
                donor = d
                receiver = r
                break
            end
        end
    end
    if donor ~= nil then
        break
    end
end
assert(donor ~= nil and receiver ~= nil, "seed 3 provides an incompatible donor/receiver pair")
local d_who = assert(donor)
local r_who = assert(receiver)

-- Walk donor straight south to y = 3 and receiver straight south to y = 2
-- in their own columns, so nobody can ever block anyone on y = 1.
local dx0 = t.pos(d_who)
local rx0 = t.pos(r_who)
walk(d_who, dx0, 3, "donor south")
walk(r_who, rx0, 2, "receiver south")

local beaker = assert(t.target_at(d_who, 1, 4, "beaker"), "beaker visible")
local syringe = assert(t.target_at(d_who, 2, 4, "syringe"), "syringe visible")
local pill = assert(t.target_at(d_who, 3, 4, "pill"), "pill visible")

-- Draw blood directly from donor (blood packs refuse syringe draws), inject beaker and pill.
walk(d_who, 2, 3, "donor to syringe")
t.click(d_who, 2, 4, syringe)
t.tick()
assert(t.hands(d_who).held == "syringe", "donor holds syringe")
local dx, dy = t.pos(d_who)
t.click(d_who, dx, dy, t.body_target(d_who, d_who))
t.tick()
t.use_self(d_who)
t.tick()
walk(d_who, 1, 3, "donor to beaker")
t.click(d_who, 1, 4, beaker)
t.tick()
assert((assert(t.contents(beaker)).blood or 0) > 0.01, "beaker received donor blood")

t.use_self(d_who)
t.tick()
dx, dy = t.pos(d_who)
t.click(d_who, dx, dy, t.body_target(d_who, d_who))
t.tick()
t.use_self(d_who)
t.tick()
walk(d_who, 3, 3, "donor to pill")
t.click(d_who, 3, 4, pill)
t.tick()
assert((assert(t.contents(pill)).blood or 0) > 0.01, "pill received donor blood")
walk(d_who, 4, 3, "donor to drop syringe")
t.drop(d_who)
t.tick()

-- Incompatible receiver sips beaker on their own tile and gets transfusion toxin in circulation.
local r_beaker = assert(t.target_at(r_who, 1, 4, "beaker"), "receiver sees beaker")
local tox_before = t.circulation(r_who).toxin or 0
walk(r_who, 1, 2, "receiver west")
walk(r_who, 1, 3, "receiver to beaker")
t.click(r_who, 1, 4, r_beaker)
t.tick()
assert(t.hands(r_who).held == "beaker", "receiver holds blood beaker")
composition.click_deck(r_who, 1, 3)
t.run_ticks(4)
local sip_tox = (t.circulation(r_who).toxin or 0) - tox_before
assert(sip_tox > 0.005, "sipping incompatible blood deposited toxin: " .. tostring(sip_tox))
t.drop(r_who)
t.tick()

-- Donor feeds the incompatible blood pill to receiver (3 s delay): pill consumed + more toxin.
walk(d_who, 3, 3, "donor back to pill")
local feed_pill = assert(t.target_at(d_who, 3, 4, "pill"), "donor sees filled pill")
t.click(d_who, 3, 4, feed_pill)
t.tick()
assert(t.hands(d_who).held == "pill", "donor holds filled pill")
walk(d_who, 2, 3, "donor beside receiver")
local rec_target = t.body_target(d_who, r_who)
t.messages(d_who)
t.click(d_who, 1, 3, rec_target)
t.run_ticks(2)
assert(said(d_who, "You try to feed a pill"), "feeding pill starts")
t.run_ticks(clock.deadline_ticks(3.0) + 4)
assert(said(d_who, "You feed the pill"), "feeding pill completes")
assert(t.count_items("pill") == 1, "fed pill was consumed (leaving the second pill)")
local after_pill_tox = (t.circulation(r_who).toxin or 0) - tox_before
assert(
    after_pill_tox > sip_tox + 0.005,
    "swallowed incompatible blood pill deposited toxin: " .. tostring(after_pill_tox)
)

-- Mixed incompatible blood + water beaker deposits toxin proportional to the
-- blood mole fraction (not total ev.moved).
walk(d_who, 2, 3, "donor to syringe tile")
walk(d_who, 4, 3, "donor to dropped syringe")
local dropped_syr = assert(t.target_at(d_who, 4, 3, "syringe"), "dropped syringe visible")
t.click(d_who, 4, 3, dropped_syr)
t.tick()
t.use_self(d_who)
t.tick()
dx, dy = t.pos(d_who)
t.click(d_who, dx, dy, t.body_target(d_who, d_who))
t.tick()
t.use_self(d_who)
t.tick()
local mix_bkr = assert(t.target_at(d_who, 4, 4, "beaker"), "mix beaker visible")
t.click(d_who, 4, 4, mix_bkr)
t.tick()
assert(t.charge(mix_bkr, "water", 1.0, { phase = "liquid" }), "charged water dilution into mix beaker")
-- Put a second blood pill aside on (3, 4) for the android + zero-blood tests.
t.use_self(d_who)
t.tick()
t.click(d_who, dx, dy, t.body_target(d_who, d_who))
t.tick()
t.use_self(d_who)
t.tick()
local extra_pill = assert(t.target_at(d_who, 4, 3, "pill"), "second pill visible")
t.click(d_who, 4, 3, extra_pill)
t.tick()
t.drop(d_who)
t.tick()
local moved_pill = assert(t.target_at(d_who, 4, 3, "pill"), "second pill to stash")
t.click(d_who, 4, 3, moved_pill)
t.tick()
walk(d_who, 3, 4, "donor to pill stash tile")
t.drop(d_who)
t.tick()
walk(d_who, 3, 3, "donor clears mix column")
-- Receiver sips diluted incompatible beaker: toxin must stay far below 0.5 * 0.05 = 0.025.
walk(r_who, 4, 2, "receiver to mix column")
walk(r_who, 4, 3, "receiver to mix beaker")
local tox_before_mix = t.circulation(r_who).toxin or 0
local r_mix_bkr = assert(t.target_at(r_who, 4, 4, "beaker"), "receiver sees mix beaker")
t.click(r_who, 4, 4, r_mix_bkr)
t.tick()
composition.click_deck(r_who, 4, 3)
t.run_ticks(4)
local mix_tox = (t.circulation(r_who).toxin or 0) - tox_before_mix
assert(
    mix_tox > 0.0002 and mix_tox < 0.005,
    "mixed blood+water sip scaled toxin by blood share: " .. tostring(mix_tox)
)
t.drop(r_who)
t.tick()
walk(r_who, 3, 2, "receiver beside donor for zero-blood test")

-- Verify feeding the pill to android_shell at (4, 1) leaves it intact with zero refusals.
walk(d_who, 3, 4, "donor to stashed pill")
local grabbed_pill = assert(t.target_at(d_who, 3, 4, "pill"), "donor grabs extra pill")
t.click(d_who, 3, 4, grabbed_pill)
t.tick()
walk(d_who, 3, 3, "donor north with pill")
walk(d_who, 4, 2, "donor beside android shell")
local shell_name_b = assert(t.bodies_at(4, 1)[1]).name
local shell_tgt_b = assert(t.target_at(d_who, 4, 1, "name:" .. shell_name_b), "android shell visible")
local refused_before_pill = #t.ledger_rows("ScriptEffectRefused")
local pills_before_android = t.count_items("pill")
t.messages(d_who)
t.click(d_who, 4, 1, shell_tgt_b)
t.run_ticks(clock.deadline_ticks(3.0) + 4)
assert(not said(d_who, "You try to feed a pill"), "pill refuses android_shell up front")
assert(not said(d_who, "You feed the pill"), "pill does not claim delivery to android_shell")
assert(t.count_items("pill") == pills_before_android, "pill stays intact on android_shell refusal")
assert(#t.ledger_rows("ScriptEffectRefused") == refused_before_pill, "no ScriptEffectRefused on android pill")

-- Exsanguinated 0-blood receiver keeps assigned blood identity and still reacts
-- to incompatible blood when fed that intact pill.
local r_orig_type = blood_type_of(crew_a, r_who)
t.set_fluid_moles(r_who, 0)
t.run_ticks(2)
assert(blood_type_of(crew_a, r_who) == -1, "zero blood cleared settled blood_identity rider")
local d_target_for_r = t.body_target(d_who, r_who)
local tox_before_zero = t.circulation(r_who).toxin or 0
t.messages(d_who)
t.click(d_who, 3, 2, d_target_for_r)
t.run_ticks(clock.deadline_ticks(3.0) + 4)
assert(said(d_who, "You feed the pill"), "intact pill feeds 0-blood receiver after android refusal")
local zero_tox = (t.circulation(r_who).toxin or 0) - tox_before_zero
assert(zero_tox > 0.005, "0-blood receiver still suffered incompatible blood toxin: " .. tostring(zero_tox))
assert(
    blood_type_of(crew_a, r_who) == r_orig_type,
    "0-blood receiver kept original blood type instead of adopting donor type"
)

-- ---- 3. Damaged lungs in 101.3 kPa air do not take vacuum damage --------
local LUNG_ARENA = [==[(
    name: "lung room",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: [ "#####", "#...#", "#####" ],
        structures: [ (2, 1, "player_spawn", { "jobs": "assistant" }) ],
    )],
    roof: [ ".....", ".....", "....." ],
)]==]

t.world(LUNG_ARENA, 0)
local wheezer = t.join("assistant")
t.run_ticks(2)
t.set_organ_damage(wheezer, "lungs", 85)
local oxy_before = oxy_of(wheezer)
t.run_seconds(8.5)
local oxy_gain = oxy_of(wheezer) - oxy_before
assert(oxy_gain < 10.0, "damaged lungs in 101.3 kPa air do not take 20 vacuum oxy: " .. tostring(oxy_gain))

-- Low plasma (0.5 kPa) deals clamped-minimum tox (< 10), not max 10.
local R_GAS = 8.314462618
local CELL_VOLUME_M3 = 3.0
local ROOM_TEMP_K = 293.15
local function moles_for_kpa(kpa: number): number
    return (kpa * 1000.0) * CELL_VOLUME_M3 / (R_GAS * ROOM_TEMP_K)
end
t.world(LUNG_ARENA, 0)
local sniffer = t.join("assistant")
t.run_ticks(2)
assert(t.foul_room(1, 1, "plasma", moles_for_kpa(0.5)), "plasma 0.5 kPa at 1,1")
assert(t.foul_room(2, 1, "plasma", moles_for_kpa(0.5)), "plasma 0.5 kPa at 2,1")
assert(t.foul_room(3, 1, "plasma", moles_for_kpa(0.5)), "plasma 0.5 kPa at 3,1")
t.run_seconds(8.5)
local low_plasma_tox = ui_controls.number(t.health(sniffer).tox)
assert(
    low_plasma_tox >= 1.0 and low_plasma_tox < 10.0,
    "0.5 kPa plasma deals minimum scaled tox, not max 10: " .. tostring(low_plasma_tox)
)

-- ---- 4. Chem packager cancel leaves zero blank pills & busy lock works ---
local PACK_ARENA = [==[(
    name: "packager ward",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [(
        rows: [ "###########", "#o.....a#g#", "###########" ],
        structures: [
            (3, 1, "player_spawn", { "jobs": "medic" }),
            (7, 1, "apn"),
        ],
        items: [ (4, 1, "beaker.libital") ],
        machines: [ (2, 1, "chem_packager") ],
        conduits: [
            (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
        ],
    )],
    roof: [ "...........", "...........", "..........." ],
)]==]

t.world(PACK_ARENA, 0)
local chemist = t.join("medic")
t.run_ticks(3)
local packager = assert(t.target_at(chemist, 2, 1, "chem_packager"), "packager visible")
local lib_bkr = assert(t.target_at(chemist, 4, 1, "beaker.libital"), "libital beaker visible")
t.click(chemist, 4, 1, lib_bkr)
t.tick()
t.click(chemist, 2, 1, packager)
t.tick()
t.click(chemist, 2, 1, packager)
t.tick()
t.messages(chemist)
ui_controls.script_action(chemist, "package")
t.run_ticks(2)
ui_controls.script_action(chemist, "package")
t.run_ticks(2)
assert(said(chemist, "already printing"), "busy lock refuses concurrent package click")
-- Walk away mid-print to interrupt the 0.75 s pill wait.
t.move(chemist, "east")
t.run_ticks(clock.deadline_ticks(1.0) + 4)
assert(t.count_items("pill") == 0, "interrupted package leaves zero blank pills")

-- ---- 5. Libital scaling + liver wear & salglu blood restore --------------
local CHEM_ARENA = [==[(
    name: "chem dosing ward",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: [ "######", "#....#", "######" ],
        structures: [
            (2, 1, "player_spawn", { "jobs": "assistant" }),
            (3, 1, "player_spawn", { "jobs": "medic" }),
        ],
        items: [ (1, 1, "beaker"), (4, 1, "beaker") ],
    )],
    roof: [ "......", "......", "......" ],
)]==]

t.world(CHEM_ARENA, 0)
local testee = t.join("assistant")
local sal_pat = t.join("medic")
t.run_ticks(3)
local micro_bkr = assert(t.target_at(testee, 1, 1, "beaker"), "micro beaker visible")
local sal_bkr = assert(t.target_at(sal_pat, 4, 1, "beaker"), "salglu beaker visible")
-- Dose tiny 0.0003 mol libital (10% of metabolism_rate = 0.003).
assert(t.charge(micro_bkr, "libital", 0.0003, { phase = "liquid" }), "charged micro libital")
t.set_health(testee, { brute = 20 })
t.tick()
t.click(testee, 1, 1, micro_bkr)
t.tick()
composition.click_deck(testee, 2, 1)
t.run_seconds(3.0)
local brute_now = ui_controls.number(t.health(testee).brute)
assert(brute_now > 19.5, "micro libital scaled healing by ev.amount: " .. tostring(brute_now))
-- Full-dose libital applies cat2 liver wear exceeding natural liver healing.
assert(t.charge(micro_bkr, "libital", 0.05, { phase = "liquid" }), "charged full libital")
composition.click_deck(testee, 2, 1)
t.run_seconds(3.0)
local liver_dmg = t.organ_damage(testee, "liver") or 0
assert(liver_dmg > 0, "libital applied cat2 liver wear")
t.drop(testee)
t.tick()

-- Salglu restores blood volume at tg's 0.00625 mol per 2 s pass on top of
-- blood_harmony (~0.025 mol in 5 s -> ~0.0375 mol total).
assert(t.charge(sal_bkr, "salglu", 0.05, { phase = "liquid" }), "charged salglu")
t.set_fluid_moles(sal_pat, 12.0)
t.tick()
local blood_before = t.circulation(sal_pat).blood or 0
t.click(sal_pat, 4, 1, sal_bkr)
t.tick()
composition.click_deck(sal_pat, 3, 1)
t.run_seconds(5.0)
local blood_after = t.circulation(sal_pat).blood or 0
assert(
    blood_after > blood_before + 0.032 and blood_after < blood_before + 0.045,
    "salglu restored blood at tg rate: " .. blood_after .. " vs " .. blood_before
)

-- ---- 6, 7, 8. Analyzer abnormalities, IV android refusal, unconscious ----
local CLINIC_ARENA = [==[(
    name: "clinic check",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: [ "######", "#....#", "#....#", "#....#", "######" ],
        structures: [
            (1, 1, "player_spawn", { "jobs": "medic" }),
            (2, 1, "player_spawn", { "jobs": "assistant" }),
            (3, 2, "iv_drip"),
        ],
        mobs: [ (4, 2, "android_shell") ],
        items: [
            (1, 2, "health_analyzer"),
            (2, 3, "wrench"),
            (3, 1, "blood_pack.o_minus"),
            (2, 2, "spray_bottle.cleaner"),
        ],
    )],
    roof: [ "......", "......", "......", "......", "......" ],
)]==]

t.world(CLINIC_ARENA, 0)
local doc = t.join("medic")
local pat = t.join("assistant")
t.run_ticks(3)

-- Unconscious / unconscious_clear state transitions (via blood below 40% without hitting crit).
t.set_fluid_moles(pat, 4.0)
t.run_seconds(2.5)
local low_body = assert(t.body(pat))
assert(not low_body.controllable and low_body.label == "Unconscious", "blood loss drops body unconscious")
t.messages(pat)
t.set_fluid_moles(pat, 14.0)
t.run_seconds(2.5)
local awake_body = assert(t.body(pat))
assert(awake_body.controllable and awake_body.label == "", "restoring blood wakes body")
assert(not said(pat, "You come to"), "faint recovery stays intentionally silent")

-- Analyzer reports failing organ, arrested + damaged heart together, and
-- abnormalities on a bloodless android_shell.
t.set_organ_damage(pat, "liver", 100)
t.set_organ_damage(pat, "heart", 50)
t.set_health(pat, { brute = 400 })
t.run_ticks(2)
local analyzer = assert(t.target_at(doc, 1, 2, "health_analyzer"), "analyzer visible")
t.click(doc, 1, 2, analyzer)
t.tick()
t.messages(doc)
t.click(doc, 2, 1, t.body_target(doc, pat))
t.tick()
local report = table.concat(t.messages(doc), " || ")
assert(report:find("Organ failure: liver.", 1, true) ~= nil, "analyzer reports failing liver: " .. report)
assert(report:find("Heart status: cardiac arrest.", 1, true) ~= nil, "analyzer reports arrested heart: " .. report)
assert(report:find("Organ damage: heart", 1, true) ~= nil, "analyzer also reports damage on arrested heart: " .. report)

local shell_name = assert(t.bodies_at(4, 2)[1]).name
assert(t.staff_action(doc, "lunatic/tfs:body_kill", { target = assert(t.bodies_at(4, 2)[1]).id }).ok, "kill android for analyzer scan")
t.run_ticks(2)
walk(doc, 3, 1, "doc beside android")
local shell_scan_target = assert(t.target_at(doc, 4, 2, "name:" .. shell_name), "android shell visible for scan")
t.messages(doc)
t.click(doc, 4, 2, shell_scan_target)
t.tick()
local android_report = table.concat(t.messages(doc), " || ")
assert(
    android_report:find("Organ failure: cybernetic brain.", 1, true) ~= nil,
    "analyzer reports organ failure on bloodless android: " .. android_report
)
walk(doc, 1, 1, "doc returns")
t.drop(doc)
t.tick()

-- IV drip refuses spray_bottle.cleaner variant.
walk(doc, 2, 2, "doc to spray bottle")
local cleaner = assert(t.target_at(doc, 2, 2, "spray_bottle.cleaner"), "cleaner spray visible")
t.click(doc, 2, 2, cleaner)
t.tick()
local stand = assert(t.target_at(doc, 3, 2, "iv_drip"), "iv stand visible")
t.messages(doc)
t.click(doc, 3, 2, stand)
t.tick()
assert(said(doc, "does not fit the IV stand"), "iv drip refuses spray_bottle.cleaner variant")
t.drop(doc)
t.tick()

-- IV drip refuses attaching to android_shell.
local pack_o = assert(t.target_at(doc, 3, 1, "blood_pack.o_minus"), "O- pack visible")
walk(doc, 2, 2, "clinic pack")
t.click(doc, 3, 1, pack_o)
t.tick()
t.click(doc, 3, 2, stand)
t.tick()
walk(doc, 2, 3, "clinic south of drip")
walk(doc, 3, 3, "clinic drag")
local shell_target = assert(t.target_at(doc, 4, 2, "name:" .. shell_name), "android shell visible")
t.messages(doc)
t.drag(doc, 3, 2, stand, 4, 2, shell_target)
t.run_ticks(clock.deadline_ticks(1.5) + 4)
assert(said(doc, "Drag the stand"), "iv drip refuses android_shell")

-- Empty the dock, drop the pack at (4, 3), then grab wrench at (2, 3) from (3, 3).
t.click(doc, 3, 2, stand)
t.run_ticks(2)
ui_controls.toggle(doc, "eject")
t.run_ticks(2)
walk(doc, 4, 3, "clinic drop pack")
t.drop(doc)
t.tick()
walk(doc, 3, 3, "clinic wrench reach")
local wrench = assert(t.target_at(doc, 2, 3, "wrench"), "wrench visible")
t.click(doc, 2, 3, wrench)
t.tick()
t.click(doc, 3, 2, stand)
t.run_ticks(4)
t.drop(doc)
t.run_ticks(clock.deadline_ticks(4.0) + 4)
assert(t.structure_at(3, 2) ~= nil, "dropping wrench mid-chore keeps iv stand intact")
assert(#t.script_errors() == 0, "medical fixes spec ran without script errors")
print("medical fixes: blood sip/pill, feed pill, lung pressure, packager, scaling, analyzer, IV, unconscious verified")
