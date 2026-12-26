local clock = require("@helpers/clock")
local surgery_window = require("@helpers/surgery_window")
local ui_controls = require("@helpers/ui_controls")

-- Staff body actions (`lib/staff_actions/{body_kill,body_restore,body_gib}.luau`)
-- run through the authenticated pack staff action seam without requiring
-- gateway persistence.

local ARENA = [==[(
    name: "staff body bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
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
            structures: [(1, 1, "player_spawn")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(ARENA, 0)
local patient = t.join()
local initial_core_k = assert(t.body(patient)).properties.core_temperature_k
t.run_ticks(3)
if initial_core_k ~= nil then
    t.run_seconds(4)
end

-- The pack's death handler latches `deceased` and arrests the heart.
t.set_health(patient, { brute = 200, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
local corpse = assert(t.body(patient))
assert(not corpse.animate, "the damaged human is a corpse")
assert(t.capacity(patient, "blood") == 0, "death arrested the heart")

-- Restore repairs the body resources and clears the pack's failed-heart
-- latch, while keeping the same session and body handle.
local patient_id = t.body_id(patient)
local restore_first = t.staff_action(patient, "lunatic/tfs:body_restore", { target = patient_id })
assert(restore_first.ok and restore_first.effects > 0, "the pack restore action runs")
local restored_core_k = assert(t.body(patient)).properties.core_temperature_k
assert(restored_core_k == initial_core_k, "restore returns the core to its initial reading")
local core_resets = t.ledger_rows("CoreTemperatureSet")
if initial_core_k == nil then
    assert(#core_resets == 0, "heatless restore records no core reset")
else
    assert(corpse.properties.core_temperature_k ~= initial_core_k, "the heated fixture drifted before restore")
    assert(#core_resets == 1 and core_resets[1].target == patient_id, "the reset names the patient")
    -- The body reading rounds to f32, while the ledger holds the authored kelvin.
    assert(
        math.abs(ui_controls.number(core_resets[1].kelvin) - initial_core_k) <= initial_core_k * 1e-7,
        "the reset records the patient's initial temperature"
    )
end
t.tick()
local restored = assert(t.body(patient))
assert(
    restored.animate and restored.controllable,
    "a fully restored human runs again"
)
assert(math.abs(restored.health - 100) < 0.01, "all body pools are clear")
-- 560 u x 0.025 mol/u, tg BLOOD_VOLUME_NORMAL (code/__DEFINES/mobs.dm:20).
assert(math.abs(assert(restored.fluid) - 14.0) < 1e-9, "blood returns to the plan normal")
assert(t.organ_damage(patient, "heart") == 0, "the failed heart is repaired")
for _, zone in ipairs({ "head", "chest", "pelvis", "l_arm", "r_arm", "l_leg", "r_leg" }) do
    local part = assert(t.parts(patient))[zone]
    assert(part and part.present, "restore keeps every human part: " .. zone)
    assert(part.brute == 0 and part.burn == 0, "restore clears harm: " .. zone)
end
local found_restore_audit = false
for _, row in ipairs(t.ledger_rows("staff_pack_action")) do
    if row.action == "lunatic/tfs:body_restore" and row.outcome == "done" then
        found_restore_audit = true
    end
end
assert(found_restore_audit, "restoration is audited on StaffPackAction as done")
assert(#t.ledger_rows("script_effect_refused") == 0, "restore emits no script effect refusals")

-- The pack's kill (`lib/staff_actions/body_kill.luau`) fails the vital
-- organs and keeps the body in the world, so staff can inspect the
-- resulting corpse before gibbing it.
-- An undeclared action answers exactly as an unmet requirement does.
local unknown = t.staff_action(patient, "lunatic/tfs:body_nothing", { target = t.body_id(patient) })
assert(not unknown.ok and unknown.refused == "staff.not_authorized", "an unknown action is not authorized")
assert(t.staff_action(patient, "lunatic/tfs:body_kill", { target = t.body_id(patient) }).ok, "a holder runs the pack's kill")
assert(not assert(t.body(patient)).animate, "staff kill leaves a stopped corpse")
assert(t.organ_damage(patient, "heart") == 100, "staff kill fails the vital heart")
assert(
    t.staff_action(patient, "lunatic/tfs:body_restore", { target = t.body_id(patient) }).ok,
    "the same body can be restored again"
)
t.tick()
assert(assert(t.body(patient)).animate, "second restore revives the killed body")

-- The pack's gib (`lib/staff_actions/body_gib.luau` -> `lib/body_ops.luau`)
-- drops carried gear, severs every seated organ and limb onto the tile via
-- `sim.entity.transfer`, mints the extra `remains`, unseats the Mind,
-- and despawns the body. The Mind/session survives without a body, and the
-- pile is visible at the body's former tile.
t.give(patient, "wrench")
assert(t.hands(patient).held == "wrench", "patient holds the wrench before gib")
local spawned_before_gib = #t.ledger_rows("ItemSpawned")
local gibbed = t.staff_action(patient, "lunatic/tfs:body_gib", { target = t.body_id(patient) })
assert(gibbed.ok and gibbed.effects > 0, "the pack gib action runs")
assert(t.bodies_at(1, 1)[1] == nil, "the body is gone")
assert(not pcall(t.body, patient), "the Mind survives without a body")
local pile = t.items_at(1, 1)
local severed_and_gear: { [string]: boolean } = {
    wrench = true,
    uniform_gray = true,
    id_assistant = true,
    breath_mask = true,
    backpack = true,
    human_head = true,
    human_chest = true,
    human_pelvis = true,
    human_l_arm = true,
    human_r_arm = true,
    human_l_leg = true,
    human_r_leg = true,
    organ_brain = true,
    organ_eyes = true,
    organ_ears = true,
    organ_tongue = true,
    organ_heart = true,
    organ_lungs = true,
    organ_liver = true,
    organ_stomach = true,
    organ_appendix = true,
}
local expected: { [string]: boolean? } = { remains = true }
for id in pairs(severed_and_gear) do
    expected[id] = true
end
for _, id in ipairs(pile) do
    expected[id] = nil
end
for id in pairs(expected) do
    error("gib left no expected item on tile: " .. id)
end
local spawned = t.ledger_rows("ItemSpawned")
local audited: { [string]: number } = {}
for index = spawned_before_gib + 1, #spawned do
    local proto = ui_controls.text(spawned[index].proto)
    audited[proto] = (audited[proto] or 0) + 1
end
assert(audited["remains"] == 1, "extra remains was minted and audited")
for id in pairs(severed_and_gear) do
    assert(audited[id] == nil, "existing gear and anatomy transferred rather than re-minted: " .. id)
end
assert(t.ledger_has("MindUnseated"), "gib unseated the Mind on the record")
local found_gib_audit = false
for _, row in ipairs(t.ledger_rows("staff_pack_action")) do
    if row.action == "lunatic/tfs:body_gib" and row.outcome == "done" then
        found_gib_audit = true
    end
end
assert(found_gib_audit, "gib action is audited on StaffPackAction as done")

-- Every kind of body leaves remains, and an android its own parts too.
local SHELL_ARENA = [==[(
    name: "staff gib plans",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [(1, 1, "player_spawn")],
            mobs: [(2, 1, "android_shell"), (3, 1, "devil"), (4, 1, "arch_devil")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==]

t.world(SHELL_ARENA, 0)
local operator = t.join()
t.run_ticks(3)
for x, plan in { [2] = "android_shell", [3] = "devil", [4] = "arch_devil" } do
    local remains = if plan == "android_shell" then "machine_remains" else "remains"
    local shell = assert(t.bodies_at(x, 1)[1], plan .. " stands on its tile")
    assert(shell.plan == plan, "the body's plan is " .. shell.plan)
    assert(t.staff_action(operator, "lunatic/tfs:body_gib", { target = shell.id }).ok, "staff gib " .. plan)
    assert(t.bodies_at(x, 1)[1] == nil, plan .. " is gone")
    assert(t.item_at(x, 1, remains) ~= nil, plan .. " leaves remains")
end
assert(t.item_at(2, 1, "android_chest") ~= nil, "the android's parts lie with its remains")
assert(#t.ledger_rows("script_effect_refused") == 0, "no gib was refused an effect")

-- Restore also replaces missing default organs (async spawn -> seat transfer),
-- clears surgical part flags, clears lying posture, and restores viability.
local SURGERY_ARENA = [==[(
    name: "staff restore surgery",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#########",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "optable"),
            ],
            items: [
                (1, 1, "scalpel"),
                (1, 1, "retractor"),
                (1, 1, "hemostat"),
                (1, 1, "circular_saw"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
    ],
)]==]

t.world(SURGERY_ARENA, 0)
local surgeon = t.join("medic")
local surgical_patient = t.join("assistant")
t.run_ticks(3)
t.rest(surgical_patient, true)
t.unequip(surgical_patient, "uniform")
t.run_ticks(2)

local TOOL_X: { [string]: number } = {
    scalpel = 3,
    retractor = 4,
    hemostat = 5,
    circular_saw = 6,
}
local moved_to: { [string]: number } = {}

local function walk_to(destination: number): ()
    local start = t.pos(surgeon)
    local step = if destination > start then 1 else -1
    for _ = 1, math.abs(destination - start) do
        t.move(surgeon, if step == 1 then "east" else "west")
        t.run_ticks(5)
    end
end

local function hold(id: string): ()
    local held = t.hands(surgeon).held
    if held ~= nil then
        local away = TOOL_X[held]
        if away ~= nil then
            walk_to(away)
            t.drop(surgeon)
            t.tick()
            moved_to[held] = away
            walk_to(1)
        else
            t.drop(surgeon)
            t.tick()
        end
    end
    local pickup = moved_to[id] or 1
    walk_to(pickup)
    local target = assert(t.target_at(surgeon, pickup, 1, id), id .. " is visible")
    t.click(surgeon, pickup, 1, target)
    t.run_ticks(2)
    walk_to(1)
    assert(t.hands(surgeon).held == id, "surgeon holds " .. id)
end

local function surg_step(tool: string, secs: number, flag: string): ()
    hold(tool)
    t.click(surgeon, 2, 1, t.body_target(surgeon, surgical_patient))
    t.run_ticks(clock.deadline_ticks(secs) + 3)
    assert(assert(t.parts(surgical_patient)).chest.flags[flag] == true, "chest flag set: " .. flag)
end

surg_step("scalpel", 1.6, "skin_cut")
surg_step("retractor", 2.4, "skin_open")
surg_step("hemostat", 2.4, "vessels_clamped")
surg_step("circular_saw", 5.4, "bone_sawed")
surg_step("scalpel", 2.4, "organs_cut")

hold("hemostat")
t.click(surgeon, 2, 1, t.body_target(surgeon, surgical_patient))
t.run_ticks(2)
local picked = surgery_window.pick(surgeon, function(choice)
    return surgery_window.choice_face(choice):find("heart", 1, true) ~= nil
end)
assert(picked ~= nil, "heart removal option listed")
t.run_ticks(clock.deadline_ticks(1.0) + 3)

assert(t.organ_damage(surgical_patient, "heart") == nil, "heart socket is empty before restore")
assert(t.capacity(surgical_patient, "blood") == 0, "missing heart drops blood capacity to zero")
t.run_seconds(45)
local surgical_corpse = assert(t.body(surgical_patient))
assert(not surgical_corpse.animate, "cardiac arrest kills the heartless patient before restore")
local resets_before_reseat = #t.ledger_rows("CoreTemperatureSet")

local organ_restore = t.staff_action(
    surgical_patient,
    "lunatic/tfs:body_restore",
    { target = t.body_id(surgical_patient) }
)
assert(organ_restore.ok and organ_restore.effects > 0, "restore spawns and reseats missing heart")
t.run_ticks(5)

local after_organ_restore = assert(t.body(surgical_patient))
local reseat_resets = t.ledger_rows("CoreTemperatureSet")
if surgical_corpse.properties.core_temperature_k ~= nil then
    assert(surgical_corpse.properties.core_temperature_k ~= initial_core_k, "the heated surgical patient drifted")
    assert(#reseat_resets == resets_before_reseat + 1, "reseating resets the heated patient's core")
    assert(reseat_resets[#reseat_resets].target == t.body_id(surgical_patient), "the reseated patient owns the reset")
else
    assert(#reseat_resets == resets_before_reseat, "the heatless surgical patient has no reset")
end
assert(t.organ_damage(surgical_patient, "heart") == 0, "restore respawned and reseated a healthy heart")
assert(
    after_organ_restore.animate and after_organ_restore.controllable,
    "reseated heart and repaired chest bring the patient back to life"
)
assert(after_organ_restore.posture == "standing", "restore clears lying posture")
assert(math.abs(assert(after_organ_restore.fluid) - 14.0) < 1e-9, "blood refilled after surgical restore")
local chest_flags = assert(t.parts(surgical_patient)).chest.flags
for _, flag in { "skin_cut", "skin_open", "vessels_clamped", "bone_sawed", "organs_cut" } do
    assert(not chest_flags[flag], "restore cleared surgical flag: " .. flag)
end
assert(
    #t.ledger_rows("script_effect_refused") == 0,
    "surgical restore emits no script_effect_refused rows"
)
