local clock = require("@helpers/clock")
local surgery_window = require("@helpers/surgery_window")

-- End-to-end vital organ rules:
--   1. Removing a healthy heart starts cardiac arrest (`when_zero` oxy+brute)
--      rather than instant death.
--   2. Letting cardiac arrest run past death latches `deceased`; seating a
--      donor heart then still requires defibrillation, which lifts oxy to
--      HALFWAY_CRIT_HEALTH (-50) and revives the patient.
--   3. Removing the brain is instant death, and reseating it still needs
--      `shock_brain` (open sawed dead head + defib) or paddles.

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

-- ---- 1 & 2. Heartless arrest lapses to death, then heart + defib revives --
t.world(ARENA, 0)
local doc = t.join("medic")
local pat = t.join("assistant")
t.run_ticks(3)
t.rest(pat, true)
t.unequip(pat, "uniform")
t.run_ticks(2)
t.set_zone(doc, "chest")

step(doc, pat, "scalpel", 1.6)
step(doc, pat, "retractor", 2.4)
step(doc, pat, "hemostat", 2.4)
step(doc, pat, "circular_saw", 5.4)
step(doc, pat, "scalpel", 2.4)
hold(doc, "hemostat")
t.click(doc, 2, 1, t.body_target(doc, pat))
t.run_ticks(2)
surgery_window.pick(doc, function(c)
    return c.op == "remove_organ" and c.socket == "heart"
end)
t.run_ticks(clock.deadline_ticks(1.0) + 3)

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

-- ---- 3. Brain removal is instant death; reseat + shock_brain revives ------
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
hold(surgeon, "hemostat")
t.click(surgeon, 2, 1, t.body_target(surgeon, victim))
t.run_ticks(2)
surgery_window.pick(surgeon, function(c)
    return c.op == "remove_organ" and c.socket == "brain"
end)
t.run_ticks(clock.deadline_ticks(1.0) + 3)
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

print("cardiac arrest: grace window, death latch, oxy lift, brain removal, and shock_brain verified")
