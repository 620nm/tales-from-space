-- LIFE IS THE LATCHED DEATH + HEART.
--
-- Crossing `dead` (or `undone`) latches the plan's `deceased` property and
-- holds `arrested` on the seated heart (`band = { lo = 0, hi = 0 }`) rather
-- than destroying it. Healing parts clears `dead` but leaves `deceased` and
-- `arrested` raised, so a corpse stays dead until shocked (or given a new
-- heart + shocked). `organ.failing` stays strictly for a genuinely ruined
-- heart, which `defib` refuses (`DEFIB_FAIL_FAILING_HEART`).

local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")
local ARENA = [==[(
    name: "theater",
    legend: { ' ': (composition: (substrate: Named("space"))), '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [ "######", "#....#", "#....#", "#....#", "######" ],
            items: [ (1, 1, "hemostat"), (1, 1, "defib"), (1, 1, "toolbox"), (2, 1, "eva_suit") ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 1, "player_spawn", { "jobs": "engineer" }),
                (2, 2, "cadaver_chamber"),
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
)]==]

local function said(who: number, needle: string)
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end

-- =====================================================================
-- Dying stops the heart, and healing the parts does not restart it.
-- =====================================================================
t.world(ARENA, 0)
local medic = t.join("medic")
local patient = t.join("assistant")
local attendant = t.join("engineer") -- somebody with a free hand for the chamber
t.run_ticks(3)

assert(assert(t.body(patient)).animate == true, "they start out alive")
assert(assert(t.organ_damage(patient, "heart")) == 0, "with an undamaged heart")

-- 200 brute of a 200-brute chest is how this game makes a corpse.
t.set_health(patient, { brute = 200 })
t.run_ticks(2)
assert(assert(t.body(patient)).animate == false, "200 brute is past the dead line")
assert(assert(t.body(patient)).label == "Dead", "and the plan says the word")
assert(
    assert(t.organ_damage(patient, "heart")) == 0,
    "...and death arrested rather than ruined the heart: " .. assert(t.organ_damage(patient, "heart"))
)
assert(assert(t.capacity(patient, "blood")) == 0, "an arrested heart circulates nothing")

-- Now heal every part back to nothing. Under the old model this alone
-- brought them back; now it clears one line and leaves the other.
t.set_health(patient, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
assert(assert(t.parts(patient)).chest.brute == 0, "the parts are whole again")
assert(
    assert(t.body(patient)).animate == false,
    "PARTS HEALED, STILL DEAD: the dead line cleared and the latch did not"
)
assert(assert(t.capacity(patient, "blood")) == 0, "heart remains arrested")

-- =====================================================================
-- REVIVAL A: a defibrillator restarts the heart.
-- =====================================================================
t.click(medic, 1, 1, assert(t.target_at(medic, 1, 1, "defib")))
t.run_ticks(2)
assert(t.hands(medic).held == "defib", "the defibrillator is in hand")

t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(2)
assert(said(medic, "charge the defibrillator"), "it charges")
-- tg's five seconds end to end (defib.dm:564-568), and the shock lands
-- at the end of it and not before.
assert(assert(t.body(patient)).animate == false, "still dead half way through")
t.run_ticks(clock.deadline_ticks(5.0) + 10)
assert(said(medic, "heart restarts"), "the shock landed")
assert(assert(t.organ_damage(patient, "heart")) < 100, "the heart is out of failure")
assert(assert(t.body(patient)).animate == true, "AND THE BODY IS ALIVE AGAIN")
assert(assert(t.capacity(patient, "blood")) > 0, "circulating")

-- =====================================================================
-- The refusals, which are tg's `can_defib` in this pack's words
-- (code/modules/mob/living/carbon/carbon.dm:784-835).
-- =====================================================================
-- The living: tg refuses them outright.
t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(3)
assert(said(medic, "heart is beating"), "you do not shock the living")

-- Thick chest suit blocks paddles (`THICKMATERIAL`).
t.click(patient, 2, 1, assert(t.target_at(patient, 2, 1, "eva_suit")))
t.run_ticks(2)
assert(t.hands(patient).held == "eva_suit", "patient picks up EVA suit")
t.equip(patient)
t.run_ticks(2)
assert(t.worn(patient).suit == "eva_suit", "patient wears EVA suit")
t.set_health(patient, { brute = 200 })
t.run_ticks(2)
t.set_health(patient, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
assert(assert(t.body(patient)).animate == false, "dead in EVA suit")
t.messages(medic)
t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(3)
assert(said(medic, "heavy suit"), "EVA suit blocks defibrillator")
assert(
    t.staff_action(medic, "lunatic/tfs:body_restore", { target = t.body_id(patient) }).ok,
    "restore revives patient so they can remove the EVA suit"
)
t.run_ticks(2)
t.unequip(patient, "suit")
t.run_ticks(2)
assert(t.worn(patient).suit == nil, "EVA suit removed")
t.set_health(patient, { brute = 200 })
t.run_ticks(2)
assert(assert(t.body(patient)).animate == false, "dead again with bare chest")

-- Too hurt to shock through: tg compares brute and burn against
-- MAX_REVIVE_BRUTE_DAMAGE 180 (code/__DEFINES/mobs.dm:554-555).
t.messages(medic)
t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(3)
assert(said(medic, "too severe"), "treat them before you shock them")

-- Heal back to 0 damage while dead, then test genuinely ruined heart.
t.set_health(patient, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)

-- Genuinely ruined heart: DEFIB_FAIL_FAILING_HEART (`carbon.dm:812-822`).
t.set_organ_damage(patient, "heart", 100)
t.run_ticks(2)
t.messages(medic)
t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(3)
assert(said(medic, "too damaged"), "defib refuses a genuinely failing heart")
t.set_organ_damage(patient, "heart", 0)
t.run_ticks(2)

-- A brain too far gone: DEFIB_FAIL_FAILING_BRAIN (carbon.dm:830-831).
-- This is the revival WINDOW, and it is a real clock — a brain
-- in a corpse decays (content/items/organ_brain.luau), and a shut,
-- powered cadaver chamber holds that decay off, so a body in one has no
-- clock running at all. Half an hour of decay is not something a
-- spec can wait out, so `t.set_organ_damage` puts the brain where the
-- decay would have.
t.set_health(patient, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
t.set_organ_damage(patient, "brain", 200)
t.run_ticks(2)
assert(assert(t.organ_damage(patient, "brain")) == 200, "the brain has decayed to failure")
t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(3)
assert(said(medic, "too far gone"), "there is nothing to shock back")
assert(assert(t.body(patient)).animate == false, "and they stay dead")

-- =====================================================================
-- The charge is a TWO-PARTY wait. A body effect is applied without a
-- reach test, so without `options.subject` on the do_after
-- (content/items/defib.luau) a medic could start the charge, have the
-- patient dragged into the next room or shut in a chamber, and still
-- land the shock at the end of it.
-- =====================================================================
t.set_organ_damage(patient, "brain", 0)
t.run_ticks(2)
assert(assert(t.body(patient)).animate == false, "a fresh corpse to work on")
t.messages(medic)

-- ---- the medic walks off mid-charge ----------------------------------
-- The USER half, which the ordinary single-party guard already watched.
-- Here for the contrast with the half below it: a corpse cannot walk
-- away by itself, so the patient half needs a guard of its own or it has
-- no way of ending at all.
t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(3)
assert(said(medic, "charge the defibrillator"), "the charge started")
for _ = 1, 3 do
    t.move(medic, "east")
    t.run_ticks(10)
end
assert(t.pos(medic) == 4, "two tiles clear of the patient: " .. t.pos(medic))
t.run_seconds(6.0)
assert(not said(medic, "heart restarts"), "a medic who walked off shocked nobody")
assert(assert(t.body(patient)).animate == false, "still dead")
for _ = 1, 3 do
    t.move(medic, "west")
    t.run_ticks(10)
end
assert(t.pos(medic) == 1, "back beside the patient")

-- ---- the patient is taken away mid-charge ----------------------------
-- A body with no tile is a body that is NOWHERE, and the guard ends the
-- wait on the same clause that catches one carried off. The stuff takes
-- four seconds and the charge five, so the charge starts one second into
-- the stuff and the close lands inside it.
local chamber = assert(t.target_at(attendant, 2, 2, "cadaver_chamber"), "the target is visible")
t.click(attendant, 2, 2, chamber)
t.run_ticks(2)
assert(assert(t.structure_at(2, 2)).state == "open", "the chamber stands open beside the patient")
t.drag(attendant, 2, 1, t.body_target(attendant, patient), 2, 2, chamber)
t.run_seconds(1.0)
t.messages(medic)
t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(3)
assert(said(medic, "charge the defibrillator"), "the charge started again")
assert(#t.bodies_at(2, 1) == 1, "with the patient still on the deck")
t.run_seconds(3.5)
assert(assert(t.structure_at(2, 2)).state == "closed", "the chamber shut on them")
assert(#t.bodies_at(2, 1) == 0, "and the patient is nowhere")
t.run_seconds(7.0)
assert(not said(medic, "heart restarts"), "a stowed patient is not shocked")
assert(assert(t.body(patient)).animate == false, "still dead in the chamber")

-- =====================================================================
-- Limbs count at 0.75, so 200 points of damage are not past reviving when
-- enough of them lie on the limbs (docs/BIOLOGY.md).
-- =====================================================================
t.world(ARENA, 0)
medic = t.join("medic")
patient = t.join("assistant")
t.run_ticks(3)

local function on_limbs(): number
    local parts = assert(t.parts(patient))
    local sum = 0
    for _, zone in { "l_arm", "r_arm", "l_leg", "r_leg" } do
        sum += ui_controls.number(parts[zone].brute)
    end
    return sum
end

t.click(medic, 1, 1, assert(t.target_at(medic, 1, 1, "toolbox")))
t.run_ticks(2)
for swing = 1, 9 do
    if on_limbs() >= 30 then
        break
    end
    assert(t.set_zone(medic, if swing % 2 == 0 then "l_leg" else "r_leg"), "aiming at a leg")
    t.click(medic, 2, 1, t.body_target(medic, patient))
    t.run_ticks(10)
end
assert(on_limbs() >= 30, "three blows landed on the limbs: " .. on_limbs())
t.drop(medic)
t.run_ticks(2)
t.set_health(patient, { oxy = 200 })
t.run_ticks(2)
assert(assert(t.body(patient)).animate == false, "they suffocated")
t.set_health(patient, { brute = 100.5, burn = 100.5, oxy = 0, tox = 0 })
t.run_ticks(2)
assert(on_limbs() >= 30, "the limbs keep their wounds")
assert(assert(t.body(patient)).animate == false, "still dead")
t.click(medic, 1, 1, assert(t.target_at(medic, 1, 1, "defib")))
t.run_ticks(2)
t.messages(medic)
t.click(medic, 2, 1, t.body_target(medic, patient))
t.run_ticks(clock.deadline_ticks(5.0) + 5)
local shocked = table.concat(t.messages(medic), " || ")
assert(shocked:find("heart restarts", 1, true) ~= nil, "limb wounds leave room for the shock: " .. shocked)
assert(assert(t.body(patient)).animate == true, "and the patient lives")

print("heart life: dying stops the heart, healing does not restart it, a defibrillator does")
