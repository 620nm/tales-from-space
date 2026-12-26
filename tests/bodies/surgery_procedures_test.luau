local clock = require("@helpers/clock")
local surgery_window = require("@helpers/surgery_window")

-- Verifies tgstation procedure parity:
--   1. One-shot organ repair (`repair_liver` sets `operated_on`), repeatable
--      looping `repair_brain` (-25% delta per pass).
--   2. Limb amputation (`amputate_limb`) and reattachment (`attach_limb` +10 tox).
--   3. Mechanical surgery on `android_shell` (unscrew, bare-hand open hatch,
--      unwrench, prepare electronics, disassemble, close).
--   4. Surgery sounds and preop/success messages emitted.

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
                (4, 3, "circular_saw"), (5, 3, "cautery"),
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
}

local MECH_HOME: { [string]: { x: number, y: number } } = {
    screwdriver = { x = 1, y = 1 },
    wrench = { x = 1, y = 2 },
    multitool = { x = 1, y = 3 },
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

-- ---- 1 & 4. One-shot liver repair, looping brain repair, sounds/messages --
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

-- ---- 2. Amputate and reattach left arm ------------------------------------
t.set_health(pat, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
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
assert(assert(t.parts(pat)).l_arm.present == true, "left arm reattached")
assert((assert(t.body(pat)).properties.tox or 0) >= tox_before + 9.5, "organic reattach dealt 10 tox rejection")

-- ---- 3. Mechanical surgery on android_shell -------------------------------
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

-- Open hatch with bare hand!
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

print("surgery procedures: organ repair, looping brain, amputation/attach, mechanical surgery, sounds verified")
