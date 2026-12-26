-- The operating computer (docs/SURGERY.md, docs/TGUI.md): a console that
-- reads the bodies on the four tiles it faces, says what each open part
-- is holding and what that admits next, and lets the surgeon standing at
-- it change what their next cut aims for.
--
-- tg's console watches one operating table and one patient
-- (code/game/machinery/computer/operating_computer.dm:96-101, :162-247).
-- This one has no table to watch, so what it draws is the neighborhood:
-- two patients laid orthogonally beside it are on the panel, one laid on
-- a corner is not.

local ui_controls = require("@helpers/ui_controls")
local surgery_window = require("@helpers/surgery_window")

local ARENA = [==[(
    name: "theater",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#o...a#",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [
                (2, 2, "player_spawn", { "jobs": "assistant" }),
                (3, 2, "player_spawn", { "jobs": "medic" }),
                (2, 3, "player_spawn", { "jobs": "engineer" }),
                (4, 2, "player_spawn", { "jobs": "captain" }),
                (5, 1, "apn"),
            ],
            items: [(2, 2, "scalpel")],
            machines: [(3, 3, "operating_computer")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

local CX, CY = 3, 3

local function row(rows: { surgery_window.RenderedRow }, label: string): surgery_window.RenderedRow?
    for _, r in ipairs(rows) do
        if r.label == label then
            return r
        end
    end
    return nil
end

local function rows_named(rows: { surgery_window.RenderedRow }, label: string): number
    local n = 0
    for _, r in ipairs(rows) do
        if r.label == label then
            n = n + 1
        end
    end
    return n
end

local function has(haystack: string?, needle: string)
    return (haystack or ""):find(needle, 1, true) ~= nil
end

t.world(ARENA, 0)
local surgeon = t.join("assistant")
local near = t.join("medic") -- (3, 2): the tile north of the console
local other = t.join("engineer") -- (2, 3): the tile west of it
local corner = t.join("captain") -- (4, 2): a corner, and therefore nobody
t.run_ticks(3)

-- ---- three patients on the deck ---------------------------------------
for _, who in ipairs({ near, other, corner }) do
    t.rest(who, true)
end
t.run_ticks(2)
assert(assert(t.body(near)).posture == "lying", "the patients are down")

-- ---- one of them gets opened up ---------------------------------------
-- Bare the chest first: a jumpsuit is what "obstructed" means
-- (content/items/uniform_*.luau `covers`).
t.unequip(near, "uniform")
t.run_ticks(2)
t.click(surgeon, 2, 2, assert(t.target_at(surgeon, 2, 2, "scalpel")))
t.run_ticks(2)
assert(t.hands(surgeon).held ~= nil, "the scalpel is in hand")
t.click(surgeon, 3, 2, t.body_target(surgeon, near))
t.run_seconds(5.0) -- the incise do_after, generously
assert(assert(t.parts(near)).chest.flags.skin_cut == true, "the chest is open")

-- ---- the console, read by a surgeon standing beside it ----------------
t.drop(surgeon) -- an empty hand is what opens a machine's window
t.run_ticks(2)
t.click(surgeon, CX, CY, assert(t.target_at(surgeon, CX, CY)))
t.run_ticks(2)

local patients = surgery_window.console_patients(surgeon)
-- TWO bodies, not three and not four: the two on orthogonal tiles. The
-- one on the corner is as absent as somebody in the next room, and the
-- surgeon -- standing on a corner themselves -- is not a patient either.
assert(#patients == 2, "two patients, one block each: got " .. #patients)

local rows = surgery_window.console_rows(surgeon)

-- ---- what the open part is holding ------------------------------------
-- TWO `chest` rows, one per patient, and for two different reasons: one
-- chest is open, and the other is what the surgeon is AIMED at, which
-- the panel draws whether or not anything is holding it (the plan's
-- `default_zone` is the chest and nobody has pressed a target key).
-- Without that second rule the console has nothing to say about a body
-- nobody has cut yet, which is no use to a surgeon deciding where to
-- start (tests/bodies/surgery/surgery_cadaver_test.luau).
assert(rows_named(rows, "chest") == 2, "the open chest and the aimed one")
local opened: surgery_window.RenderedRow? = nil
local untouched: surgery_window.RenderedRow? = nil
for _, r in ipairs(rows) do
    if r.label == "chest" then
        if has(r.value, "skin_cut") then
            opened = r
        else
            untouched = r
        end
    end
end
assert(opened ~= nil, "one chest names the states it is holding")
assert(
    has(opened.value, "vessels_unclamped"),
    "both of them: " .. opened.value
)
assert(
    has(opened.value, "/s"),
    "with what it is bleeding: " .. opened.value
)
assert(
    untouched ~= nil and untouched.value == "\u{2014}",
    "and the other is holding nothing: "
        .. tostring(untouched and untouched.value)
)
-- Each patient's blood row follows its own heading. The cut chest bleeds;
-- the untouched chest keeps the stable, volume-only reading.
local blood_by_section: { [string]: surgery_window.RenderedRow } = {}
local blood_count = 0
for _, readout in ipairs(rows) do
    if readout.label == "blood" then
        assert(blood_by_section[readout.section] == nil, "one blood row per patient")
        blood_by_section[readout.section] = readout
        blood_count += 1
    end
end
assert(blood_count == 2, "both patient blocks have blood rows: " .. blood_count)

local opened_row: surgery_window.RenderedRow = assert(opened)
local untouched_row: surgery_window.RenderedRow = assert(untouched)
local bleeding_blood = blood_by_section[opened_row.section]
assert(bleeding_blood ~= nil, "the cut patient's blood row follows its heading")
local stable_blood = blood_by_section[untouched_row.section]
assert(stable_blood ~= nil, "the untouched patient's blood row follows its heading")

local function liters(reading: string): number
    local digits = assert(reading:match("^(%d+%.%d%d) L"), "expected liters: " .. reading)
    return assert(tonumber(digits))
end
assert(liters(bleeding_blood.value) < liters(stable_blood.value), "the cut patient has lost blood")
local rate_value = tonumber(bleeding_blood.value:match("(%d+%.%d+) mL/s"))
assert(
    rate_value ~= nil and rate_value > 0,
    "the bleeding patient has a positive milliliter rate: " .. bleeding_blood.value
)
-- Nothing is wrong with the head and nobody is aiming at it, so the head
-- is not on the panel.
assert(row(rows, "head") == nil, "a part with nothing wrong with it is not a row")

-- ---- and what it admits next ------------------------------------------
-- tg's `show_as_next_step` beside `get_recommended_tool`
-- (_operation.dm:596-607, :818-820): the operation's own name, and the
-- word for the first implement its file declares.
local retract = row(rows, "retract the skin")
assert(retract ~= nil, "an incision may be held open")
assert(retract.value == "retractor", "with a retractor: " .. retract.value)
local mend = row(rows, "mend the incision")
assert(mend ~= nil, "...or closed again")
assert(mend.value == "cautery", "with a cautery: " .. mend.value)
-- Not this one: clamping wants the skin RETRACTED, and it is only cut.
assert(row(rows, "clamp the bleeders") == nil, "the state does not admit it yet")
-- And not this one either, for a different reason: cauterizing your own
-- wound is `self_only`, and this chest belongs to somebody else. A
-- catalog that offered it would be offering a click the click chain then
-- refuses.
assert(row(rows, "cauterize your own wound") == nil, "a self-only step is nobody else's")

-- ---- the aim ----------------------------------------------------------
-- One button per part slot of the SURGEON's own plan, and pressing one
-- is what their next click means.
local scope = assert(t.ui_document(surgeon), "console document scope")
local head_btn = ui_controls.find(surgeon, "/zone/head", scope)
assert(head_btn ~= nil, "the panel offers the head as a target")
assert(head_btn.text == "head", "labeled out of the plan: " .. tostring(head_btn.text))

surgery_window.console_set_zone(surgeon, "head")
t.run_ticks(2)

-- The same scalpel, the same patient, a different part.
t.click(surgeon, 2, 2, assert(t.target_at(surgeon, 2, 2, "scalpel")))
t.run_ticks(2)
t.click(surgeon, 3, 2, t.body_target(surgeon, near))
t.run_seconds(5.0) -- the incise do_after, generously
assert(assert(t.parts(near)).head.flags.skin_cut == true, "the head is where the cut landed")

print("operating computer: four tiles, the state that is there, the next step, and the aim")
