local clock = require("@helpers/clock")
local surgery_window = require("@helpers/surgery_window")

-- End-to-end vital organ and cardiac arrest rules:
--   1. Removing a healthy heart starts cardiac arrest (`when_zero` oxy+brute)
--      rather than instant death; letting it run past death latches `deceased`,
--      and donor heart + defib lifts oxy to HALFWAY_CRIT_HEALTH (-50) to revive.
--   2. Removing the brain is instant death; reseating it needs `shock_brain`.
--   3. Unpreserved corpse hearts decay while `arrested` (no `heals = false`).
--   4. Transplanting an `arrested` corpse heart into a living patient leaves
--      them animate with 0 blood flow; defib restarts the arrested heart.
--   5. `shock_brain` on a corpse at health -150 refuses revival, deals 50 brain
--      damage, and preserves the `deceased` latch.
--   6. Heartless `arrest_grace_s = 60` stays alive at 50 s even with health
--      kept clear, then kills once > 60 s lapses.

local ARENA = [==[(
    name: "cardiac arrest theater",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "#########", "#.......#", "#.......#", "#.......#", "#########" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "optable"),
            ],
            items: [
                (1, 3, "scalpel"), (2, 3, "retractor"), (3, 3, "hemostat"),
                (4, 3, "circular_saw"), (5, 3, "cautery"),
                (6, 3, "organ_heart"), (7, 3, "defib"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

local HOME: { [string]: { x: number, y: number } } = {
    scalpel = { x = 1, y = 3 },
    retractor = { x = 2, y = 3 },
    hemostat = { x = 3, y = 3 },
    circular_saw = { x = 4, y = 3 },
    cautery = { x = 5, y = 3 },
    organ_heart = { x = 6, y = 3 },
    defib = { x = 7, y = 3 },
}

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

local function return_held(actor: number): ()
    local held = t.hands(actor).held
    if held == nil then
        return
    end
    local home = HOME[held]
    if home ~= nil then
        walk(actor, home.x, home.y)
    end
    t.drop(actor)
    t.tick()
end

local function hold(actor: number, id: string): ()
    if t.hands(actor).held == id then
        walk(actor, 1, 1)
        return
    end
    return_held(actor)
    local home = assert(HOME[id], "home for " .. id)
    walk(actor, home.x, home.y - 1)
    local target = assert(t.target_at(actor, home.x, home.y, id), id .. " visible")
    t.click(actor, home.x, home.y, target)
    t.run_ticks(2)
    assert(t.hands(actor).held == id, "holds " .. id)
    walk(actor, 1, 1)
end

local function step(actor: number, target: number, tool: string, secs: number): ()
    hold(actor, tool)
    t.click(actor, 2, 1, t.body_target(actor, target))
    t.run_ticks(clock.deadline_ticks(secs) + 4)
end

local function open_chest(doc: number, pat: number): ()
    t.set_zone(doc, "chest")
    step(doc, pat, "scalpel", 1.6)
    step(doc, pat, "retractor", 2.4)
    step(doc, pat, "hemostat", 2.4)
    step(doc, pat, "circular_saw", 5.4)
    step(doc, pat, "scalpel", 2.4)
end

local function remove_organ(doc: number, pat: number, socket: string): ()
    hold(doc, "hemostat")
    t.click(doc, 2, 1, t.body_target(doc, pat))
    t.run_ticks(2)
    surgery_window.pick(doc, function(c)
        return c.op == "remove_organ" and c.socket == socket
    end)
    t.run_ticks(clock.deadline_ticks(1.0) + 3)
end

-- ---- 1. Heartless arrest lapses to death, then heart + defib revives ------
t.world(ARENA, 0)
local doc = t.join("medic")
local pat = t.join("assistant")
t.run_ticks(3)
t.rest(pat, true)
t.unequip(pat, "uniform")
t.run_ticks(2)

open_chest(doc, pat)
remove_organ(doc, pat, "heart")
assert(t.organ_damage(pat, "heart") == nil, "heart removed")
assert(assert(t.body(pat)).animate == true, "alive during cardiac arrest grace")
assert(assert(t.capacity(pat, "blood")) == 0, "no blood flow")

-- Wait until when_zero (+4 oxy/s, +1 brute/s) kills the patient.
t.run_seconds(45)
assert(assert(t.body(pat)).animate == false, "cardiac arrest killed the patient")

-- Seat donor heart and close: deceased latch keeps them dead until paddles.
hold(doc, "organ_heart")
t.click(doc, 2, 1, t.body_target(doc, pat))
t.run_ticks(clock.deadline_ticks(1.0) + 3)
assert(t.organ_damage(pat, "heart") ~= nil, "donor heart seated")
assert(assert(t.body(pat)).animate == false, "still dead until shocked")
step(doc, pat, "cautery", 2.4)

-- Defib lifts suffocation oxy toward -50 and revives into crit.
hold(doc, "defib")
t.click(doc, 2, 1, t.body_target(doc, pat))
t.run_ticks(clock.deadline_ticks(5.0) + 12)
local revived = assert(t.body(pat))
assert(revived.animate == true, "defib revived cardiac-arrest patient")
assert(revived.health >= -50.1, "defib lifted oxy into crit: " .. revived.health)

-- ---- 2. Brain removal is instant death; reseat + shock_brain revives ------
t.world(ARENA, 0)
local surgeon = t.join("medic")
local victim = t.join("assistant")
t.run_ticks(3)
t.rest(victim, true)
t.run_ticks(2)
t.set_zone(surgeon, "head")

step(surgeon, victim, "scalpel", 1.6)
step(surgeon, victim, "retractor", 2.4)
step(surgeon, victim, "hemostat", 2.4)
step(surgeon, victim, "circular_saw", 5.4)
step(surgeon, victim, "scalpel", 2.4)
remove_organ(surgeon, victim, "brain")
assert(t.organ_damage(victim, "brain") == nil, "brain removed")
assert(assert(t.body(victim)).animate == false, "brain removal is instant death")

-- Pick up the removed brain off the patient's tile and reinsert it.
return_held(surgeon)
walk(surgeon, 1, 1)
t.click(surgeon, 2, 1, assert(t.target_at(surgeon, 2, 1, "organ_brain")))
t.run_ticks(2)
assert(t.hands(surgeon).held == "organ_brain", "surgeon holds brain")
t.click(surgeon, 2, 1, t.body_target(surgeon, victim))
t.run_ticks(clock.deadline_ticks(1.0) + 3)
assert(t.organ_damage(victim, "brain") ~= nil, "brain reseated")
assert(assert(t.body(victim)).animate == false, "deceased latch holds after brain reseat")

-- `shock_brain` on open sawed dead head with defib revives the victim.
hold(surgeon, "defib")
t.click(surgeon, 2, 1, t.body_target(surgeon, victim))
t.run_ticks(clock.deadline_ticks(5.0) + 12)
assert(assert(t.body(victim)).animate == true, "shock_brain revived the patient")
assert((assert(t.organ_damage(victim, "brain"))) >= 15, "shock_brain dealt 15 brain damage")

-- ---- 3. Corpse heart decays while arrested --------------------------------
t.world(ARENA, 0)
local decay_pat = t.join("assistant")
t.run_ticks(3)
t.set_health(decay_pat, { brute = 200 })
t.run_ticks(2)
assert(assert(t.body(decay_pat)).animate == false, "patient is dead")
local heart_before = assert(t.organ_damage(decay_pat, "heart"))
t.run_seconds(30)
local heart_after = assert(t.organ_damage(decay_pat, "heart"))
assert(
    heart_after > heart_before + 5,
    "unpreserved corpse heart decays while arrested: " .. heart_before .. " -> " .. heart_after
)

-- ---- 4. Living arrested-heart transplant + defib restart ------------------
t.world(ARENA, 0)
local l_doc = t.join("medic")
local l_pat = t.join("assistant")
t.run_ticks(3)
walk(l_pat, 3, 1)
t.unequip(l_pat, "uniform")
t.drop(l_pat)
t.tick()
walk(l_pat, 2, 1)
t.rest(l_pat, true)
t.run_ticks(2)

open_chest(l_doc, l_pat)
t.set_health(l_pat, { brute = 200 })
t.run_ticks(2)
remove_organ(l_doc, l_pat, "heart")
return_held(l_doc)
-- Move the removed arrested heart to (3, 1) to keep it separate from the donor heart.
walk(l_doc, 1, 1)
t.click(l_doc, 2, 1, assert(t.target_at(l_doc, 2, 1, "organ_heart")))
t.run_ticks(2)
walk(l_doc, 3, 2)
t.drop(l_doc)
t.tick()
-- Seat the fresh donor heart from (6, 3), heal, and defib to revive.
hold(l_doc, "organ_heart")
t.click(l_doc, 2, 1, t.body_target(l_doc, l_pat))
t.run_ticks(clock.deadline_ticks(1.0) + 3)
t.set_health(l_pat, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
hold(l_doc, "defib")
t.click(l_doc, 2, 1, t.body_target(l_doc, l_pat))
t.run_ticks(clock.deadline_ticks(5.0) + 12)
assert(assert(t.body(l_pat)).animate == true, "patient living with fresh heart")
-- Remove fresh heart while living, discard at (4, 2), and insert arrested heart from (3, 2).
remove_organ(l_doc, l_pat, "heart")
return_held(l_doc)
walk(l_doc, 1, 1)
t.click(l_doc, 2, 1, assert(t.target_at(l_doc, 2, 1, "organ_heart")))
t.run_ticks(2)
walk(l_doc, 4, 2)
t.drop(l_doc)
t.tick()
walk(l_doc, 3, 1)
t.click(l_doc, 3, 2, assert(t.target_at(l_doc, 3, 2, "organ_heart")))
t.run_ticks(2)
walk(l_doc, 1, 1)
t.click(l_doc, 2, 1, t.body_target(l_doc, l_pat))
t.run_ticks(clock.deadline_ticks(1.0) + 3)
assert(t.organ_damage(l_pat, "heart") ~= nil, "arrested heart seated in living patient")
assert(assert(t.body(l_pat)).animate == true, "living patient still animate")
assert(assert(t.capacity(l_pat, "blood")) == 0, "arrested heart gives 0 blood flow")
-- Defib restarts the arrested heart on the living patient!
hold(l_doc, "defib")
t.click(l_doc, 2, 1, t.body_target(l_doc, l_pat))
t.run_ticks(clock.deadline_ticks(5.0) + 12)
assert(assert(t.capacity(l_pat, "blood")) > 0, "defib restarted arrested heart on living patient")

-- ---- 5. shock_brain refuses revival when health stays <= -100 -------------
t.world(ARENA, 0)
local s_doc = t.join("medic")
local s_pat = t.join("assistant")
t.run_ticks(3)
t.rest(s_pat, true)
t.run_ticks(2)
t.set_zone(s_doc, "head")
step(s_doc, s_pat, "scalpel", 1.6)
step(s_doc, s_pat, "retractor", 2.4)
step(s_doc, s_pat, "hemostat", 2.4)
step(s_doc, s_pat, "circular_saw", 5.4)
t.set_health(s_pat, { brute = 100, burn = 0, oxy = 99, tox = 0 })
t.run_ticks(2)
assert(assert(t.body(s_pat)).animate == true, "still alive at health -99")
t.set_health(s_pat, { brute = 120, burn = 20, oxy = 139, tox = 0 })
t.run_ticks(2)
assert(assert(t.body(s_pat)).animate == false, "patient dead at health -179")
local brain_before = assert(t.organ_damage(s_pat, "brain"))
hold(s_doc, "defib")
t.click(s_doc, 2, 1, t.body_target(s_doc, s_pat))
t.run_ticks(clock.deadline_ticks(5.0) + 12)
local after_shock = assert(t.body(s_pat))
assert(after_shock.animate == false, "shock_brain refused revival at health -129")
assert(
    math.abs((after_shock.properties.oxy or 0) - 89) < 1,
    "shock_brain healed 50 oxy: " .. tostring(after_shock.properties.oxy)
)
assert(
    (assert(t.organ_damage(s_pat, "brain"))) >= brain_before + 49,
    "failed shock_brain dealt 50 brain damage"
)
-- Clearing all wounds must NOT auto-revive because `deceased` stayed latched.
t.set_health(s_pat, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(3)
assert(assert(t.body(s_pat)).animate == false, "deceased latch preserved after failed shock_brain")

-- ---- 6. 60 s arrest_grace_s kills even with health kept above -100 --------
t.world(ARENA, 0)
local g_doc = t.join("medic")
local g_pat = t.join("assistant")
t.run_ticks(3)
t.rest(g_pat, true)
t.unequip(g_pat, "uniform")
t.run_ticks(2)

open_chest(g_doc, g_pat)
remove_organ(g_doc, g_pat, "heart")
for sec = 1, 5 do
    t.set_health(g_pat, { brute = 0, burn = 0, oxy = 0, tox = 0 })
    t.run_seconds(10)
    assert(assert(t.body(g_pat)).animate == true, "still alive at " .. (sec * 10) .. "s arrest grace")
end
t.set_health(g_pat, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_seconds(15)
assert(assert(t.body(g_pat)).animate == false, "arrest_grace_s expired after 60s")

print("cardiac arrest: grace 60s, corpse decay, living arrest defib, lethal oxy refusal, and shock_brain verified")
