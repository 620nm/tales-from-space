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
)]==]

t.world(ARENA, 0)
local patient = t.join()
t.run_ticks(3)

-- The pack's death handler stops the heart when the dead line is crossed.
t.set_health(patient, { brute = 200, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
assert(not assert(t.body(patient)).animate, "the damaged human is a corpse")
assert(t.organ_damage(patient, "heart") == 100, "death stopped the heart")

-- Restore repairs the body resources and clears the pack's failed-heart
-- latch, while keeping the same session and body handle.
local restore_first = t.staff_action(patient, "lunatic/tfs:body_restore", { target = t.body_id(patient) })
assert(restore_first.ok and restore_first.effects > 0, "the pack restore action runs")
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
-- `sim.entity.transfer`, mints the extra `staff_remains`, unseats the Mind,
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
local expected: { [string]: boolean? } = { staff_remains = true }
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
assert(audited["staff_remains"] == 1, "extra staff_remains was minted and audited")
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
