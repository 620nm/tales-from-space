local ui_controls = require("@helpers/ui_controls")
local clock = require("@helpers/clock")
local surgery_window = require("@helpers/surgery_window")

-- Verifies tgstation procedure parity:
--   1. One-shot organ repair (`repair_liver` sets `operated_on`), repeatable
--      looping `repair_brain` (-25% delta per pass).
--   2. Limb amputation (`amputate_limb`) clears surgical flags and reattachment
--      (`attach_limb`) stays clean with 0 blood leak and +10 tox rejection.
--   3. `tend_bruises` terminates cleanly without a phantom extra pass.
--   4. `close_incision_self` accepts `cautery` (5 burn) and standing `suture`
--      (0 burn).
--   5. Mechanical surgery on `android_shell` (unscrew, open hatch, prepare
--      electronics, unwrench, prosthetic organ swap, deceased latch on brain
--      loss, `repair_brain_mechanic` keeps dead latch, `reboot_brain` revives,
--      wrench endoskeleton, screw shell, disassemble limb).
--   6. Surgery sounds and grammatical preop messages emitted.

local ARENA = [==[(
    name: "procedures theater",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "########", "#......#", "#......#", "#......#", "########" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "optable"),
            ],
            items: [
                (1, 3, "scalpel"), (2, 3, "retractor"), (3, 3, "hemostat"),
                (4, 3, "circular_saw"), (5, 3, "cautery"), (6, 3, "suture"),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
)]==]

local MECH_ARENA = [==[(
    name: "mech theater",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "######", "#....#", "#....#", "#....#", "######" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (3, 1, "optable"),
            ],
            mobs: [ (2, 1, "android_shell") ],
            items: [
                (1, 1, "screwdriver"), (1, 2, "wrench"), (1, 3, "multitool"),
                (2, 3, "crowbar"), (3, 3, "defib"),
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

local HOME: { [string]: { x: number, y: number } } = {
    scalpel = { x = 1, y = 3 },
    retractor = { x = 2, y = 3 },
    hemostat = { x = 3, y = 3 },
    circular_saw = { x = 4, y = 3 },
    cautery = { x = 5, y = 3 },
    suture = { x = 6, y = 3 },
}

local MECH_HOME: { [string]: { x: number, y: number } } = {
    screwdriver = { x = 1, y = 1 },
    wrench = { x = 1, y = 2 },
    multitool = { x = 1, y = 3 },
    crowbar = { x = 2, y = 3 },
    defib = { x = 3, y = 3 },
}

local function has_sound(list: { string }, needle: string): boolean
    for _, s in list do
        if s == needle then
            return true
        end
    end
    return false
end

local function said(who: number, needle: string): boolean
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end

local function walk(actor: number, tx: number, ty: number): ()
    for _ = 1, 12 do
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
    assert(fx == tx and fy == ty, "walked to " .. tx .. "," .. ty .. " got " .. fx .. "," .. fy)
end

local function return_tool(
    actor: number,
    table_map: { [string]: { x: number, y: number } },
    back_x: number,
    back_y: number
): ()
    local held = t.hands(actor).held
    if held == nil then
        walk(actor, back_x, back_y)
        return
    end
    local home = table_map[held]
    if home ~= nil then
        walk(actor, home.x, home.y)
    end
    t.drop(actor)
    t.tick()
    walk(actor, back_x, back_y)
end

local function hold_from(
    actor: number,
    id: string,
    table_map: { [string]: { x: number, y: number } },
    back_x: number,
    back_y: number,
    stand_dx: number,
    stand_dy: number
): ()
    if t.hands(actor).held == id then
        walk(actor, back_x, back_y)
        return
    end
    if t.hands(actor).held ~= nil then
        local cur = assert(t.hands(actor).held)
        local cur_home = table_map[cur]
        if cur_home ~= nil then
            walk(actor, cur_home.x, cur_home.y)
        end
        t.drop(actor)
        t.tick()
    end
    local home = assert(table_map[id], "home for " .. id)
    walk(actor, home.x + stand_dx, home.y + stand_dy)
    local target = assert(t.target_at(actor, home.x, home.y, id), id .. " visible")
    t.click(actor, home.x, home.y, target)
    t.run_ticks(2)
    assert(t.hands(actor).held == id, "holds " .. id)
    walk(actor, back_x, back_y)
end

local function step_on(actor: number, x: number, y: number, target: SpecObservedTarget, tool: string, secs: number): ()
    hold_from(actor, tool, HOME, 1, 1, 0, -1)
    t.click(actor, x, y, target)
    t.run_ticks(clock.deadline_ticks(secs) + 4)
end

-- ---- 1 & 6. One-shot liver repair, looping brain repair, sounds/messages --
t.world(ARENA, 0)
local doc = t.join("medic")
local pat = t.join("assistant")
t.run_ticks(3)
-- Drop the jumpsuit off the operating table so amputating l_arm leaves only
-- the severed limb on (2, 1) instead of dropping the held uniform over it.
walk(pat, 3, 1)
t.unequip(pat, "uniform")
t.drop(pat)
t.tick()
walk(pat, 2, 1)
t.rest(pat, true)
t.run_ticks(2)

t.set_zone(doc, "chest")
t.sounds(doc)
t.messages(doc)
step_on(doc, 2, 1, t.body_target(doc, pat), "scalpel", 1.6)
local heard = t.sounds(doc)
assert(has_sound(heard, "surgery_scalpel1"), "incise preop sound played")
assert(has_sound(heard, "surgery_scalpel2"), "incise success sound played")
assert(said(doc, "begin to make an incision"), "incise preop message sent")
step_on(doc, 2, 1, t.body_target(doc, pat), "retractor", 2.4)
step_on(doc, 2, 1, t.body_target(doc, pat), "hemostat", 2.4)
step_on(doc, 2, 1, t.body_target(doc, pat), "circular_saw", 5.4)
step_on(doc, 2, 1, t.body_target(doc, pat), "scalpel", 2.4)

t.set_organ_damage(pat, "liver", 80)
t.run_ticks(2)
hold_from(doc, "scalpel", HOME, 1, 1, 0, -1)
t.click(doc, 2, 1, t.body_target(doc, pat))
t.run_ticks(clock.deadline_ticks(5.2 * 1.05) + 6)
local liver_after = assert(t.organ_damage(pat, "liver"))
assert(liver_after < 20, "liver repaired to ~10%: " .. liver_after)

-- Operated-on liver must be refused for a second repair.
t.set_organ_damage(pat, "liver", 80)
t.run_ticks(2)
t.messages(doc)
t.click(doc, 2, 1, t.body_target(doc, pat))
t.run_ticks(2)
assert(said(doc, "nothing to do"), "operated_on prevents repeat liver repair")

-- Looping brain repair (-25% of 200 = -50 per pass).
t.set_health(pat, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
t.set_zone(doc, "head")
step_on(doc, 2, 1, t.body_target(doc, pat), "scalpel", 1.6)
step_on(doc, 2, 1, t.body_target(doc, pat), "retractor", 2.4)
step_on(doc, 2, 1, t.body_target(doc, pat), "hemostat", 2.4)
step_on(doc, 2, 1, t.body_target(doc, pat), "circular_saw", 5.4)
t.set_organ_damage(pat, "brain", 120)
t.run_ticks(2)
hold_from(doc, "hemostat", HOME, 1, 1, 0, -1)
t.click(doc, 2, 1, t.body_target(doc, pat))
t.run_ticks(2)
surgery_window.pick(doc, function(c)
    return c.op == "repair_brain"
end)
t.run_ticks(clock.deadline_ticks(10.0 * 1.05) + 6)
local after_one = assert(t.organ_damage(pat, "brain"))
assert(after_one < 80, "brain repair healed delta -50: " .. after_one)
-- Let second pass finish while looping.
t.run_ticks(clock.deadline_ticks(10.0 * 1.05) + 6)
local after_two = assert(t.organ_damage(pat, "brain"))
assert(after_two < after_one, "brain repair looped for second pass: " .. after_two)

-- ---- 2. Amputate and reattach left arm cleanly ----------------------------
t.set_zone(doc, "chest")
step_on(doc, 2, 1, t.body_target(doc, pat), "cautery", 2.4)
t.set_zone(doc, "head")
step_on(doc, 2, 1, t.body_target(doc, pat), "cautery", 2.4)
t.set_health(pat, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
assert((assert(t.body(pat)).leak_rates.blood or 0) == 0, "patient has no blood leak before arm amputation")
t.set_zone(doc, "l_arm")
step_on(doc, 2, 1, t.body_target(doc, pat), "scalpel", 1.6)
step_on(doc, 2, 1, t.body_target(doc, pat), "retractor", 2.4)
step_on(doc, 2, 1, t.body_target(doc, pat), "hemostat", 2.4)
step_on(doc, 2, 1, t.body_target(doc, pat), "circular_saw", 5.4)
hold_from(doc, "circular_saw", HOME, 1, 1, 0, -1)
t.click(doc, 2, 1, t.body_target(doc, pat))
t.run_ticks(clock.deadline_ticks(6.4) + 6)
assert(assert(t.parts(pat)).l_arm.present == false, "left arm amputated")
assert(t.item_at(2, 1, "human_l_arm") ~= nil, "severed arm lies on deck")

local tox_before = assert(t.body(pat)).properties.tox or 0
return_tool(doc, HOME, 1, 1)
-- Stand the patient and step them east to uncover the severed arm on (2, 1).
t.rest(pat, false)
t.run_ticks(2)
t.move(pat, "east")
t.run_ticks(8)
local arm_target = assert(t.target_at(doc, 2, 1, "human_l_arm"), "severed arm visible once uncovered")
t.click(doc, 2, 1, arm_target)
t.run_ticks(2)
assert(t.hands(doc).held == "human_l_arm", "holds severed arm")
walk(doc, 1, 1)
walk(pat, 2, 1)
t.rest(pat, true)
t.run_ticks(2)
t.click(doc, 2, 1, t.body_target(doc, pat))
t.run_ticks(clock.deadline_ticks(3.2) + 6)
local attached_arm = assert(t.parts(pat)).l_arm
assert(attached_arm.present == true, "left arm reattached")
for flag, held in attached_arm.flags do
    assert(not held, "reattached limb has no leftover flag: " .. flag)
end
assert((assert(t.body(pat)).leak_rates.blood or 0) == 0, "reattached limb does not leak blood")
assert((assert(t.body(pat)).properties.tox or 0) >= tox_before + 9.5, "organic reattach dealt 10 tox rejection")

-- ---- 3 & 4. tend_bruises loop termination & close_incision_self -----------
t.world(ARENA, 0)
local s_doc = t.join("medic")
local s_pat = t.join("assistant")
t.run_ticks(3)
walk(s_pat, 3, 1)
t.unequip(s_pat, "uniform")
t.drop(s_pat)
t.tick()
walk(s_pat, 2, 1)
t.rest(s_pat, true)
t.run_ticks(2)
t.set_zone(s_doc, "chest")
t.set_zone(s_pat, "chest")
step_on(s_doc, 2, 1, t.body_target(s_doc, s_pat), "scalpel", 1.6)
assert(assert(t.parts(s_pat)).chest.flags.skin_cut == true, "chest incised for tend test")

t.set_health(s_pat, { brute = 4, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
hold_from(s_doc, "hemostat", HOME, 1, 1, 0, -1)
local started_before = #t.ledger_rows("DoAfterStarted")
t.click(s_doc, 2, 1, t.body_target(s_doc, s_pat))
t.run_ticks(clock.deadline_ticks(2.5) * 3 + 4)
assert(ui_controls.number(assert(t.parts(s_pat)).chest.brute) == 0, "tend_bruises cleared brute to 0")
assert(
    #t.ledger_rows("DoAfterStarted") == started_before + 1,
    "tend_bruises stopped after one pass with no phantom loop"
)

-- Self-close with cautery deals 5 burn.
return_tool(s_doc, HOME, 1, 1)
t.rest(s_pat, false)
t.run_ticks(2)
hold_from(s_pat, "cautery", HOME, 2, 1, 0, -1)
t.rest(s_pat, true)
t.run_ticks(2)
local px, py = t.pos(s_pat)
t.click(s_pat, px, py, t.body_target(s_pat, s_pat))
t.run_ticks(clock.deadline_ticks(4.8) + 6)
assert(not assert(t.parts(s_pat)).chest.flags.skin_cut, "self-close with cautery shut incision")
assert(ui_controls.number(assert(t.parts(s_pat)).chest.burn) >= 4.9, "self-close with cautery dealt 5 burn")

-- Self-close with suture works while standing and deals 0 burn.
t.set_health(s_pat, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
step_on(s_doc, 2, 1, t.body_target(s_doc, s_pat), "scalpel", 1.6)
assert(assert(t.parts(s_pat)).chest.flags.skin_cut == true, "chest incised again")
t.rest(s_pat, false)
t.run_ticks(2)
hold_from(s_pat, "suture", HOME, 2, 1, 0, -1)
px, py = t.pos(s_pat)
t.click(s_pat, px, py, t.body_target(s_pat, s_pat))
t.run_ticks(clock.deadline_ticks(4.8) + 6)
assert(not assert(t.parts(s_pat)).chest.flags.skin_cut, "standing self-close with suture shut incision")
assert(ui_controls.number(assert(t.parts(s_pat)).chest.burn) == 0, "self-close with suture dealt 0 burn")

-- ---- 5. Mechanical surgery on android_shell -------------------------------
t.world(MECH_ARENA, 0)
local tech = t.join("medic")
t.run_ticks(3)
local shell_name = assert(t.bodies_at(2, 1)[1]).name
-- Stand at (2, 2) so tech is adjacent to both the shell (2, 1) and optable (3, 1).
walk(tech, 2, 2)
local optable = assert(t.target_at(tech, 3, 1, "optable"), "optable visible")
local shell_from = assert(t.target_at(tech, 2, 1, "name:" .. shell_name), "android shell visible")
t.drag(tech, 2, 1, shell_from, 3, 1, optable)
t.run_ticks(clock.deadline_ticks(2.0) + 4)
local function shell()
    return assert(t.bodies_at(3, 1)[1])
end
local function shell_target(): SpecObservedTarget
    local target = assert(t.target_at(tech, 3, 1, "name:" .. shell_name), "android shell visible")
    return target
end
assert(shell().posture == "lying", "android shell laid on optable")

t.set_zone(tech, "head")

-- Unscrew shell with screwdriver.
hold_from(tech, "screwdriver", MECH_HOME, 2, 1, 1, 0)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(2.4) + 5)
assert(assert(shell().parts).head.flags.skin_cut == true, "shell unscrewed")

-- Open hatch with bare hand.
return_tool(tech, MECH_HOME, 2, 1)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(1.0) + 5)
assert(assert(shell().parts).head.flags.skin_open == true, "hatch opened bare-handed")
assert(assert(shell().parts).head.flags.vessels_clamped == true, "vessels_clamped set by open_hatch")

-- Prepare electronics (multitool), unwrench endoskeleton (wrench).
hold_from(tech, "multitool", MECH_HOME, 2, 1, 1, 0)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(2.4) + 5)
assert(assert(shell().parts).head.flags.organs_cut == true, "electronics prepared")

hold_from(tech, "wrench", MECH_HOME, 2, 1, 1, 0)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(2.4) + 5)
assert(assert(shell().parts).head.flags.bone_sawed == true, "endoskeleton unwrenched")

-- Prosthetic organ remove (crowbar) and reinsert (brain is the sole choice,
-- since seated organs block `disassemble_limb`).
hold_from(tech, "crowbar", MECH_HOME, 2, 1, 0, -1)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(1.0) + 5)
assert(assert(shell().parts).head.organs.brain == false, "cybernetic brain removed")
assert(shell().animate == false, "android dead without brain")

return_tool(tech, MECH_HOME, 2, 1)
local brain_item = assert(t.target_at(tech, 3, 1, "organ_cybernetic_brain"), "cyber brain visible")
t.click(tech, 3, 1, brain_item)
t.run_ticks(2)
assert(t.hands(tech).held == "organ_cybernetic_brain", "holds cybernetic brain")
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(1.0) + 5)
assert(assert(shell().parts).head.organs.brain ~= false, "cybernetic brain reinserted")
assert(shell().animate == false, "deceased latch holds after brain reinsert")

-- Staff-kill fails the brain; neural debugging repairs it while keeping the
-- deceased latch until `reboot_brain` with defib clears it.
assert(t.staff_action(tech, "lunatic/tfs:body_kill", { target = shell().id }).ok, "staff kill android")
t.run_ticks(2)
hold_from(tech, "multitool", MECH_HOME, 2, 1, 1, 0)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(10.0 * 1.15) * 2 + 10)
assert(shell().animate == false, "repair_brain_mechanic does not clear deceased latch")

assert((shell().properties.oxy or 0) == 0, "reboot_brain starts with zero oxy")
hold_from(tech, "defib", MECH_HOME, 2, 1, 0, -1)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(5.0) + 12)
assert(shell().animate == true, "reboot_brain revived the android shell")

-- Wrench endoskeleton (sole choice while brain blocks `disassemble_limb`)
-- and screw shell shut.
hold_from(tech, "wrench", MECH_HOME, 2, 1, 1, 0)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(2.4) + 5)
assert(not assert(shell().parts).head.flags.bone_sawed, "endoskeleton wrenched back")

hold_from(tech, "screwdriver", MECH_HOME, 2, 1, 1, 0)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(2.4) + 5)
assert(not assert(shell().parts).head.flags.skin_open, "shell screwed shut")

-- Disassemble left arm after unscrewing + opening hatch.
t.set_zone(tech, "l_arm")
hold_from(tech, "screwdriver", MECH_HOME, 2, 1, 1, 0)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(2.4) + 5)
return_tool(tech, MECH_HOME, 2, 1)
t.click(tech, 3, 1, shell_target())
t.run_ticks(clock.deadline_ticks(1.0) + 5)
hold_from(tech, "wrench", MECH_HOME, 2, 1, 1, 0)
t.click(tech, 3, 1, shell_target())
t.run_ticks(2)
surgery_window.pick(tech, function(c)
    return c.op == "disassemble_limb"
end)
t.run_ticks(clock.deadline_ticks(2.0) + 5)
assert(assert(shell().parts).l_arm.present == false, "android left arm disassembled")
assert(t.item_at(3, 1, "android_l_arm") ~= nil, "android_l_arm lies on table tile")

print("surgery procedures: organ repair, clean attach, tend stop, self-close, android latch/reboot verified")
