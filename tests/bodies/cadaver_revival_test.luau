local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")
local surgery_window = require("@helpers/surgery_window")

-- Bringing back a body the surgical way.
--
-- tests/heart_life_test.luau proves the MODEL and the defibrillator. This
-- proves the other revival path: a patient 200 brute past the plan's dead
-- line, which is what a surgeon finds on the table.
--
-- The whole loop: lay it out, strip it, treat the wound that killed it,
-- open the chest, take the stopped heart out, put a living one in. It sits
-- up in crit.
--
-- Order matters and is the surgeon's, not the spec's: `tend_bruises`
-- requires cut or open skin (`content/lib/medical/surgery_organic.luau`),
-- so tending comes after the incision and brings brute low enough that
-- `saw_bone` (+50), `incise_organs` (+10), and `close_incision` (-40)
-- leave the body below the defibrillator's 180 brute ceiling.

local ARENA = [==[(
    name: "morgue theater",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#Gao..#",
                "#######",
            ],
            items: [
                (4, 1, "scalpel"), (4, 1, "retractor"), (4, 1, "hemostat"),
                (4, 1, "circular_saw"), (4, 1, "cautery"), (4, 1, "organ_heart"),
                (4, 2, "defib"),
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (5, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 2, "optable"),
                (2, 3, "apn"),
            ],
            conduits: [
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(ARENA, 0)
local surgeon = t.join("medic")
local patient = t.join("assistant")
t.run_ticks(3)

-- The strip panel is a pack script document (`content/lib/strip.luau`): one
-- row per declared equipment slot in `data.slots`, named by the slot's label.
local function slot_row(panel: ui_controls.Record, label: string): ui_controls.Record?
    local data = ui_controls.record(panel.data)
    for _, r in ui_controls.rows(data.slots or {}) do
        if r.label == label then
            return r
        end
    end
    return nil
end

for _ = 1, 3 do
    t.move(surgeon, "east")
    t.run_ticks(8)
end
assert(t.pos(surgeon) == 4, "beside the patient: " .. t.pos(surgeon))

-- ---- the body on the deck ---------------------------------------------
-- 200 brute crosses the plan's `dead` line, the plan's handler arrests the
-- heart on that crossing without ruining it, and the corpse therefore
-- carries a stopped heart (`arrested`) beside the wound.
t.set_health(patient, { brute = 200 })
t.run_ticks(2)
local found = t.bodies_at(5, 1)
assert(#found == 1, "one body on the deck")
local corpse_name = found[1].name
assert(found[1].animate == false, "it is dead")
assert(found[1].label == "Dead", "in the pack's own word")
assert(assert(found[1].parts).chest.organs.heart, "with its heart still in its chest")
assert(ui_controls.number(assert(found[1].parts).chest.brute) == 200, "and the wound on it")

-- ---- onto the table, and out of the jumpsuit --------------------------
local optable = assert(t.target_at(surgeon, 3, 2, "optable"))
-- Laying a body out takes two seconds (`content/lib/body_drag.luau`),
-- so this waits the do_after out.
t.drag(surgeon, 5, 1, assert(t.target_at(surgeon, 5, 1, "name:" .. corpse_name)), 3, 2, optable)
t.run_ticks(clock.deadline_ticks(2.0) + 2)
local function corpse()
    return t.bodies_at(3, 2)[1]
end
assert(corpse() ~= nil and corpse().posture == "lying", "laid out on the table")

t.drag(
    surgeon,
    3,
    2,
    assert(t.target_at(surgeon, 3, 2, "name:" .. corpse_name)),
    4,
    1,
    t.body_target(surgeon, surgeon)
)
t.run_ticks(2)
assert(slot_row(ui_controls.state(surgeon, "strip"), "Uniform") ~= nil, "the strip panel opened")
ui_controls.press(surgeon, "/strip/uniform")
t.run_ticks(clock.deadline_ticks(4.0) + 10)
assert(corpse().worn.uniform == nil, "the jumpsuit is off")

local function hold(id: string)
    if t.hands(surgeon).held ~= nil then
        t.drop(surgeon)
        t.tick()
    end
    t.click(surgeon, 4, 1, assert(t.target_at(surgeon, 4, 1, id)))
    t.run_ticks(2)
    assert(t.hands(surgeon).held == id, "the surgeon holds the " .. id)
end
local function step(tool, ticks, done, why)
    hold(tool)
    t.click(surgeon, 3, 2, assert(t.target_at(surgeon, 3, 2, "name:" .. corpse_name)))
    t.run_ticks(ticks)
    assert(done(), why)
end
local function states()
    return assert(corpse().parts).chest.flags
end

assert(t.set_zone(surgeon, "chest"), "aiming at the chest")

-- ---- 1. incise, then tend the wound that killed it --------------------
-- In tgstation, `tend_bruises` requires cut or open skin and loops until
-- canceled or healed. Let it loop until brute is well below 150 so the
-- later saw/incise/close cycle stays under the defib's 180 brute ceiling.
step("scalpel", clock.deadline_ticks(1.6) + 8, function()
    return states().skin_cut
end, "incised")
step("hemostat", clock.deadline_ticks(2.5) * 8 + 8, function()
    return ui_controls.number(assert(corpse().parts).chest.brute) < 150
end, "tended below 150")
local past: { [string]: boolean } = {}
for _, id in corpse().thresholds do
    past[id] = true
end
assert(not past.dead, "the dead line is clear")
assert(past.undone, "and the deceased latch is not")
assert(corpse().animate == false, "STILL DEAD, and that is the point of the whole model")

-- ---- 2. open the chest ------------------------------------------------
step("retractor", clock.deadline_ticks(2.4) + 7, function()
    return states().skin_open
end, "retracted")
-- With brute > 0 on open skin, hemostat offers both tend_bruises and clamp_bleeders.
hold("hemostat")
t.click(surgeon, 3, 2, assert(t.target_at(surgeon, 3, 2, "name:" .. corpse_name)))
t.run_ticks(2)
surgery_window.pick(surgeon, function(choice)
    return choice.op == "clamp_bleeders"
end)
t.run_ticks(clock.deadline_ticks(2.4) + 7)
assert(states().vessels_clamped, "clamped")
step("circular_saw", clock.deadline_ticks(5.4) + 7, function()
    return states().bone_sawed
end, "sawed")
step("scalpel", clock.deadline_ticks(2.4) + 7, function()
    return states().organs_cut
end, "organs cut")

-- ---- 3. take the arrested heart out -----------------------------------
hold("hemostat")
t.click(surgeon, 3, 2, assert(t.target_at(surgeon, 3, 2, "name:" .. corpse_name)))
t.run_ticks(2)
surgery_window.pick(surgeon, function(choice)
    return choice.op == "remove_organ" and choice.socket == "heart"
end)
t.run_ticks(clock.deadline_ticks(3.0))
assert(assert(corpse().parts).chest.organs.heart == false, "the socket is empty")
assert(corpse().animate == false, "no heart at all is no more alive than an arrested one")

-- ---- 4. ...put a fresh heart in, close up, and shock ------------------
hold("organ_heart")
t.click(surgeon, 3, 2, assert(t.target_at(surgeon, 3, 2, "name:" .. corpse_name)))
t.run_ticks(clock.deadline_ticks(3.0))
assert(assert(corpse().parts).chest.organs.heart ~= false, "a heart is seated")
assert(corpse().animate == false, "deceased latch still needs paddles")

step("cautery", clock.deadline_ticks(2.4) + 7, function()
    return not states().skin_open and not states().skin_cut
end, "closed")

if t.hands(surgeon).held ~= nil then
    t.drop(surgeon)
    t.tick()
end
t.click(surgeon, 4, 2, assert(t.target_at(surgeon, 4, 2, "defib")))
t.run_ticks(2)
assert(t.hands(surgeon).held == "defib", "the surgeon holds the defib")
t.click(surgeon, 3, 2, assert(t.target_at(surgeon, 3, 2, "name:" .. corpse_name)))
t.run_ticks(clock.deadline_ticks(5.0) + 12)
assert(corpse().animate == true, "AND THE CADAVER IS ALIVE after heart swap + paddles")
assert(
    corpse().label == "Critical",
    "in crit, not on its feet -- it is still carrying the wound that killed it: "
        .. tostring(corpse().label)
)

print("cadaver revival: incised, tended, swapped, closed, and shocked back")
