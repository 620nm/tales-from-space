local clock = require("@helpers/clock")
local surgery_window = require("@helpers/surgery_window")

-- The heart swap the charter promises on a proper table (docs/SURGERY.md
-- §6.3, tg's replace-a-failing-heart workflow). On an operating table the
-- modifier is 1.0 and nothing can fail, so this is the OTHER half of the
-- shaft test: the full sequence down to the organ, the choice window, and
-- the cardiac-arrest clock that starts the moment the heart comes out and
-- stops when a new one seats.

local ARENA = [==[(
    name: "theater",
    legend: { ' ': (composition: (substrate: Named("space"))), '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [ "#########", "#.......#", "#########" ],
            structures: [(1, 1, "player_spawn", { "jobs": "medic" }), (2, 1, "player_spawn", { "jobs": "assistant" }), (2, 1, "optable")],
            items: [
                (1, 1, "scalpel"), (1, 1, "retractor"), (1, 1, "hemostat"),
                (1, 1, "circular_saw"), (1, 1, "cautery"), (1, 1, "organ_heart"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
    ],
)]==]

t.world(ARENA, 0)
local surgeon = t.join("medic")
local patient = t.join("assistant")
t.run_ticks(3)
t.rest(patient, true)
t.unequip(patient, "uniform") -- bare the chest (Strip is B3)
t.run_ticks(2)
assert(
    assert(t.body(patient)).posture == "lying" and assert(t.body(patient)).controllable,
    "the patient is on the table, awake for now"
)
assert(t.worn(patient).uniform == nil, "the chest is bared")

local PX, PY = 2, 1
local TOOL_X = {
    scalpel = 3,
    retractor = 4,
    hemostat = 5,
    circular_saw = 6,
    cautery = 7,
}
local moved_to = {}

local function has(states, name)
    return states[name] == true
end

local function walk_to(destination)
    local start = t.pos(surgeon)
    local step = if destination > start then 1 else -1
    for offset = 1, math.abs(destination - start) do
        t.move(surgeon, if step == 1 then "east" else "west")
        t.run_ticks(5)
        assert(t.pos(surgeon) == start + offset * step, "the tool aisle stays clear")
    end
end

local function hold(id: string)
    local held = t.hands(surgeon).held
    if held ~= nil then
        -- Keep spent tools off the pickup tile so their sprites cannot cover the next tool.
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
    local target = assert(t.target_at(surgeon, pickup, 1, id), id .. " is visible to pick up")
    t.click(surgeon, pickup, 1, target)
    t.run_ticks(2)
    walk_to(1)
    assert(t.hands(surgeon).held == id, "the surgeon holds the " .. id)
end

-- A single-attempt operation on the table: click once, wait it out, and
-- assert it landed (0 % failure, so no loop).
local function step(tool: string, secs: number, done: () -> boolean, why: string)
    hold(tool)
    t.click(surgeon, PX, PY, t.body_target(surgeon, patient))
    t.run_ticks(clock.deadline_ticks(secs) + 3)
    assert(done(), why)
end

-- The open-up sequence, each step nothing can fail on the table.
step("scalpel", 1.6, function()
    return has(assert(t.parts(patient)).chest.flags, "skin_cut")
end, "incised")
step("retractor", 2.4, function()
    return has(assert(t.parts(patient)).chest.flags, "skin_open")
end, "retracted")
step("hemostat", 2.4, function()
    return has(assert(t.parts(patient)).chest.flags, "vessels_clamped")
end, "clamped")
step("circular_saw", 5.4, function()
    return has(assert(t.parts(patient)).chest.flags, "bone_sawed")
end, "sawed")
step("scalpel", 2.4, function()
    return has(assert(t.parts(patient)).chest.flags, "organs_cut")
end, "organs cut")

-- The heart is whole and beating, so the socket is reachable and the
-- removal is offered — but so are the other chest organs, so a hemostat
-- here opens the CHOICE WINDOW rather than performing one thing.
hold("hemostat")
t.click(surgeon, PX, PY, t.body_target(surgeon, patient))
t.run_ticks(2)
local picked = surgery_window.pick(surgeon, function(choice)
    return surgery_window.choice_face(choice):find("heart", 1, true) ~= nil
end)
assert(picked ~= nil, "the window lists the heart among the organs to remove")

-- Take the heart out: with `arrest_grace_s = 60` on `organ_heart`, the
-- patient stays alive in cardiac arrest while `blood.when_zero` accrues
-- oxygen and brute damage (`human/life.dm:292-295`, `_heart.dm:113-160`).
t.run_ticks(clock.deadline_ticks(1.0) + 3) -- the 1 s removal
assert(t.organ_damage(patient, "heart") == nil, "the heart socket is empty")
assert(assert(t.capacity(patient, "blood")) == 0, "no blood circulates without a heart")
assert(assert(t.body(patient)).animate == true, "cardiac arrest grace keeps the patient alive")
local oxy_before = assert(t.body(patient)).properties.oxy or 0
local health_before = assert(t.body(patient)).health
t.run_seconds(6.0)
local after_arrest = assert(t.body(patient))
assert(after_arrest.animate == true, "still inside the arrest grace window")
assert((after_arrest.properties.oxy or 0) > oxy_before, "cardiac arrest accrues oxygen loss")
assert(after_arrest.health < health_before - 20, "cardiac arrest accrues oxy and brute loss")
assert(t.count_items("organ_heart") >= 2, "the old heart is on the deck beside the donor")

-- Seat the donor heart before death: circulation returns with no paddles needed.
hold("organ_heart")
t.click(surgeon, PX, PY, t.body_target(surgeon, patient))
t.run_ticks(clock.deadline_ticks(1.0) + 3) -- the 1 s insertion
assert(t.organ_damage(patient, "heart") ~= nil, "a heart is seated in the socket")
assert(assert(t.organ_damage(patient, "heart")) < 40, "and it is in good order")
assert(assert(t.capacity(patient, "blood")) > 0, "blood circulates again")
assert(
    assert(t.body(patient)).animate and assert(t.body(patient)).controllable,
    "STILL ALIVE: timely donor heart needs no paddles"
)

-- Close up. The bone states and the incision clear, and 40 of the saw's
-- 50 brute is mended on the way out.
step("cautery", 2.4, function()
    local s = assert(t.parts(patient)).chest.flags
    return not has(s, "skin_open") and not has(s, "skin_cut")
end, "closed")
assert(assert(t.body(patient)).leak_rates.blood == 0, "and no longer bleeding")

print("heart: swapped on the table with 0 failures; cardiac arrest between hearts, alive after")
