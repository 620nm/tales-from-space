local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")
local surgery_window = require("@helpers/surgery_window")

-- Surgery on a corpse.
--
-- Every other surgery spec operates on a living patient. This one runs the
-- loop on a body past the plan's own dead line -- lay it on the table, take
-- the jumpsuit off, cut -- because that loop is what tg's autopsy and
-- revival surgeries are FOR, and tg puts no living requirement on any
-- operation at all (`code/modules/surgery/operations/_operation.dm`
-- declares no such flag; `operation_autopsy.dm` and
-- `operation_revival.dm` are corpse work by definition).
--
-- The console is the same question asked without a hand in it: what
-- this part admits NEXT (`sim/surgery/available.rs`). A corpse a
-- surgeon can cut is a corpse the console must be able to talk about.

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
            items: [(4, 1, "scalpel"), (4, 1, "retractor")],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (5, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 2, "optable"),
                (2, 3, "apc"),
            ],
            machines: [(2, 2, "operating_computer")],
            conduits: [
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==]

t.world(ARENA, 0)
local surgeon = t.join("medic")
local patient = t.join("assistant")
t.run_ticks(3)

-- A document's words are labels: `{id=…}` for one the engine names,
-- `{text=…}` for one content wrote (docs/tgui/labels.md).
local word = ui_controls.word

local function said(who, needle)
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end
-- The strip panel is a pack script document (`content/lib/strip.luau`): one
-- row per declared equipment slot in `data.slots`, named by the slot's label.
local function slot_row(panel: ui_controls.Record, label: string): ui_controls.Record?
    local data = ui_controls.record(panel.data)
    for _, r in ipairs(ui_controls.rows(data.slots or {})) do
        if r.label == label then
            return r
        end
    end
    return nil
end

-- ...and the operating computer renders labeled rows from its script UI.
local function row(rows: { surgery_window.RenderedRow }, label: string): surgery_window.RenderedRow?
    for _, r in ipairs(rows) do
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
-- Burned and not beaten: burns open no bleeder, and the console's aimed row
-- below has to be holding nothing.
t.set_health(patient, { burn = 200 })
t.run_ticks(2)
local found = t.bodies_at(5, 1)
assert(#found == 1, "one body on the deck")
local corpse_name = found[1].name
assert(found[1].label == "Dead", "and the plan calls it dead")

-- `t.bodies_at` reads the corpse where it lies.
local function on_table()
    local here = t.bodies_at(3, 2)
    return here[1]
end

-- ---- onto the table ---------------------------------------------------
local optable = assert(t.target_at(surgeon, 3, 2, "optable"))
-- Laying a body out takes two seconds (`content/lib/body_drag.luau`),
-- so this waits the do_after out.
t.drag(surgeon, 5, 1, assert(t.target_at(surgeon, 5, 1, "name:" .. corpse_name)), 3, 2, optable)
t.run_ticks(clock.deadline_ticks(2.0) + 2)
assert(on_table() ~= nil, "the cadaver is on the table")
assert(on_table().posture == "lying", "laid out on it")

-- ---- out of the jumpsuit ----------------------------------------------
-- The uniform covers the chest (content/items/uniform_gray.luau), which
-- is the `obstructed` refusal, and the cross-body strip is how it comes
-- off (tests/strip_test.luau).
t.drop(surgeon)
t.run_ticks(2)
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
local wardrobe = ui_controls.record(assert(t.ui(surgeon, "strip"), "the drag opened its strip panel"))
local worn_row = slot_row(wardrobe, "Uniform")
assert(worn_row ~= nil and worn_row.state == "worn", "it is wearing the jumpsuit")
ui_controls.press(surgeon, "/strip/uniform")
t.run_ticks(clock.deadline_ticks(4.0) + 10)
assert(on_table().worn.uniform == nil, "the jumpsuit is off")

-- ---- what the console says BEFORE the first cut -----------------------
-- The other half of the same complaint: a surgeon at the console was
-- told nothing about how to begin. Two causes, and this spec holds both
-- down. The dead gate above was one; the other is that the panel drew a
-- part only once something was already holding it, so it had nothing to
-- say until after the incision it was supposed to be recommending. The
-- AIMED part is drawn now, which is the only part tg's own console ever
-- draws steps for (operating_computer.dm:222-227).
t.move(surgeon, "west")
t.run_ticks(8)
assert(t.pos(surgeon) == 3, "beside the console")
assert(t.set_zone(surgeon, "chest"), "aiming at the chest")
t.click(surgeon, 2, 2, assert(t.target_at(surgeon, 2, 2)))
t.run_ticks(2)

local console_rows = surgery_window.console_rows(surgeon)
local aimed = row(console_rows, "chest")
assert(aimed ~= nil, "the part the next click lands on is on the panel")
assert(
    aimed.value == "\u{2014}",
    "with nothing holding it yet: " .. tostring(aimed.value)
)
local first = row(console_rows, "make an incision")
assert(first ~= nil, "and the console says how to begin")
assert(first.value == "scalpel", "naming the tool: " .. tostring(first.value))
-- A part nothing is wrong with and nobody is aiming at is still not a
-- row: the panel is a readout, not a catalog of everything possible.
assert(row(console_rows, "left leg") == nil, "an unaimed, untouched part is not a row")

t.move(surgeon, "east")
t.run_ticks(8)
assert(t.pos(surgeon) == 4, "back beside the table")

-- ---- and the cut ------------------------------------------------------
t.click(surgeon, 4, 1, assert(t.target_at(surgeon, 4, 1, "scalpel")))
t.run_ticks(2)
assert(t.hands(surgeon).held == "scalpel", "the scalpel is back in hand")
assert(t.set_zone(surgeon, "chest"), "aiming at the chest")

local parked = #t.ledger_rows("DoAfterStarted")
t.click(surgeon, 3, 2, assert(t.target_at(surgeon, 3, 2, "name:" .. corpse_name)))
t.run_ticks(2)
assert(not said(surgeon, "nothing to do"), "a bare, laid-out cadaver has work in it")
assert(#t.ledger_rows("DoAfterStarted") > parked, "the incision parked")
t.run_ticks(clock.deadline_ticks(5.0))
assert(assert(on_table().parts).chest.flags.skin_cut == true, "and the chest is open")

print("cadaver surgery: laid out, stripped and opened")
