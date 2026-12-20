local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")

-- Undressing somebody else, and what it unblocks.
--
-- The whole point of the feature is the last two assertions: surgery
-- refuses a covered zone (tests/surgery_refusal_test.luau proves the
-- refusal), and until now there was no way to uncover one on a body
-- that was not your own.  So this spec runs the loop end to end -- drag
-- the cadaver onto yourself, read the wardrobe, take the jumpsuit off,
-- watch it land on the deck -- and then puts a scalpel to the chest
-- that was covered a moment ago.
--
-- tg: /datum/element/strippable's mouse-drop hook and its strip menu
-- (code/datums/elements/strippable.dm:36-63, :355-390).

local ARENA = [==[(
    name: "ward",
    legend: { ' ': (composition: (substrate: Named("space"))), '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [ "######", "#....#", "######" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "engineer" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
            ],
            items: [ (1, 1, "scalpel"), (2, 1, "eva_suit") ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==]

t.world(ARENA, 0)
local crewman = t.join("engineer")
local cadaver = t.join("assistant")
t.run_ticks(3)

local AX, AY = 1, 1 -- the crewman
local CX, CY = 2, 1 -- the body being worked on

local function said(who: number, needle: string): boolean
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end
local function has(list: { string }, id: string): boolean
    for _, v in ipairs(list) do
        if v == id then
            return true
        end
    end
    return false
end

local function strip_slots(panel: ui_controls.Record): { ui_controls.Record }
    local data = ui_controls.record(panel.data)
    assert(data.kind == "strip", "strip script document carries kind='strip'")
    return ui_controls.rows(data.slots or {})
end

-- One panel row, by the slot LABEL on its left -- which is the only
-- half of a row that never changes. Every declared slot is a row, in
-- the order content/part_tree.luau declares them.
local function row(panel: ui_controls.Record, label: string): ui_controls.Record?
    for _, r in ipairs(strip_slots(panel)) do
        if r.label == label then
            return r
        end
    end
    return nil
end

local function row_labels(panel: ui_controls.Record): string
    local out = {}
    for _, r in ipairs(strip_slots(panel)) do
        table.insert(out, ui_controls.text(r.label))
    end
    return table.concat(out, ",")
end

-- ---- the drag opens the wardrobe --------------------------------------
assert(t.worn(cadaver).uniform ~= nil, "roundstart puts them in a jumpsuit")
t.drag(crewman, CX, CY, t.body_target(crewman, cadaver), AX, AY, t.body_target(crewman, crewman))
t.run_ticks(2)
local panel =
    ui_controls.record(assert(t.ui(crewman, "strip"), "dragging a body onto yourself opens its strip panel"))
assert(panel.document == "script" and panel.channel == "strip", "strip uses a world-bound script document")
local order = row_labels(panel)
local uniform = row(panel, "Uniform")
assert(uniform ~= nil and uniform.state == "worn", "the filled slot is strip-ready")
assert(uniform.item == "gray jumpsuit", "and names the worn garment")
-- An empty slot the crewman is not holding anything for says empty and has no button.
local suit = row(panel, "Suit")
assert(suit ~= nil and suit.state == "empty", "the empty suit slot is named and bare")
assert(ui_controls.find(crewman, "/strip/suit") == nil, "empty slot renders no strip button")

-- ---- covered slot hides occupancy & refuses strip ---------------------
t.click(cadaver, CX, CY, assert(t.target_at(cadaver, CX, CY, "eva_suit")))
t.run_ticks(2)
t.equip(cadaver)
t.run_ticks(2)
assert(t.worn(cadaver).suit == "eva_suit", "cadaver put on the EVA suit")
local covered_panel = ui_controls.record(assert(t.ui(crewman, "strip"), "strip panel refreshed"))
local covered_uniform = row(covered_panel, "Uniform")
assert(
    covered_uniform ~= nil and covered_uniform.state == "covered" and covered_uniform.item == nil,
    "EVA suit conceals uniform without leaking item name or occupancy"
)
assert(ui_controls.find(crewman, "/strip/uniform") == nil, "covered slot renders no strip button")

-- Strip the EVA suit (8.0 s pack delay) to uncover uniform again.
ui_controls.press(crewman, "/strip/suit")
t.run_ticks(clock.deadline_ticks(4.0) + 2)
assert(t.worn(cadaver).suit == "eva_suit", "EVA suit takes 8s, still worn at 4s")
t.run_ticks(clock.deadline_ticks(4.0) + 6)
assert(t.worn(cadaver).suit == nil, "EVA suit removed after 8s")
assert(has(t.items_at(CX, CY), "eva_suit"), "EVA suit landed at feet")

-- ---- mid-wait cover aborts silently -----------------------------------
local uncovered_panel = ui_controls.record(assert(t.ui(crewman, "strip"), "uniform uncovered"))
local uncovered_uniform = row(uncovered_panel, "Uniform")
assert(uncovered_uniform ~= nil and uncovered_uniform.state == "worn", "uniform uncovered again")
ui_controls.press(crewman, "/strip/uniform")
t.run_ticks(2)
t.click(cadaver, CX, CY, assert(t.target_at(cadaver, CX, CY, "eva_suit")))
t.run_ticks(2)
t.equip(cadaver)
t.run_ticks(2)
local _ = t.messages(crewman)
local _ = t.messages(cadaver)
t.run_ticks(clock.deadline_ticks(4.0) + 6)
assert(t.worn(cadaver).uniform ~= nil, "mid-wait cover must abort stripping uniform")
assert(
    #t.messages(crewman) == 0 and #t.messages(cadaver) == 0,
    "mid-wait cover aborts silently without disclosing chat to actor or wearer"
)

-- Take the EVA suit back off via self-unequip so we can run the full loop.
t.unequip(cadaver, "suit")
t.run_ticks(2)
t.drop(cadaver)
t.run_ticks(2)

-- ---- the strip: parked, then landed -----------------------------------
local stripped_before = #t.ledger_rows("lunatic/tfs:stripped")
ui_controls.press(crewman, "/strip/uniform")
t.run_ticks(2)
assert(#t.ledger_rows("DoAfterStarted") > 0, "the strip parked")
assert(t.worn(cadaver).uniform ~= nil, "and nothing has come off yet")
assert(said(cadaver, "starts taking your"), "the victim is told it is happening")

-- The jumpsuit takes the pack default of four seconds (tg `strip_delay`, items.dm:164).
t.run_ticks(clock.deadline_ticks(4.0) + 5)
assert(t.worn(cadaver).uniform == nil, "the slot is empty")
assert(has(t.items_at(CX, CY), "uniform_gray"), "and it landed at their feet")
assert(#t.ledger_rows("lunatic/tfs:stripped") > stripped_before, "the record names both people")
assert(said(crewman, "You take"), "and the crewman is told what they did")

-- ---- what it was FOR --------------------------------------------------
-- The same click that said "covered" in tests/surgery_refusal_test.luau
-- now finds a bare chest and starts cutting.
t.rest(cadaver, true)
t.run_ticks(2)
t.click(crewman, 1, 1, assert(t.target_at(crewman, 1, 1, "scalpel")))
t.run_ticks(2)
local parked = #t.ledger_rows("DoAfterStarted")
t.click(crewman, CX, CY, t.body_target(crewman, cadaver))
t.run_ticks(2)
assert(not said(crewman, "covered"), "nothing is in the way any more")
assert(#t.ledger_rows("DoAfterStarted") > parked, "the incision parked")

-- ---- and back the other way ------------------------------------------
t.drop(crewman)
t.run_ticks(2)
t.click(crewman, CX, CY, assert(t.target_at(crewman, CX, CY, "uniform_gray")))
t.run_ticks(2)
assert(t.hands(crewman).held == "uniform_gray", "the jumpsuit is back in hand")

t.drag(crewman, CX, CY, t.body_target(crewman, cadaver), AX, AY, t.body_target(crewman, crewman))
t.run_ticks(2)
local after = ui_controls.record(assert(t.ui(crewman, "strip"), "strip panel open for dress"))
assert(
    row_labels(after) == order,
    "the rows did not move when the jumpsuit came off: " .. row_labels(after) .. " vs " .. order
)
local refill = row(after, "Uniform")
assert(refill ~= nil and refill.state == "dress", "the empty slot offers to be filled")
assert(refill.item == "gray jumpsuit", "and names the held garment")
assert(ui_controls.find(crewman, "/dress/uniform") ~= nil, "dress button is rendered")

local dressed = #t.ledger_rows("lunatic/tfs:dressed")
ui_controls.press(crewman, "/dress/uniform")
t.run_ticks(2)
assert(t.worn(cadaver).uniform == nil, "still in hand while the do_after runs")
t.run_ticks(clock.deadline_ticks(4.0) + 5) -- the 4 s dress default, like the strip
assert(t.worn(cadaver).uniform ~= nil, "and worn again at the end of it")
assert(t.hands(crewman).held == nil, "out of the hand that carried it")
assert(#t.ledger_rows("lunatic/tfs:dressed") > dressed, "the record names who dressed whom")
assert(said(cadaver, "puts"), "and the wearer is told it happened to them")

-- ---- walking out of reach closes the world-bound strip document -------
t.rest(cadaver, false)
t.run_ticks(2)
t.move(cadaver, "east")
t.run_ticks(8)
t.move(cadaver, "east")
t.run_ticks(clock.deadline_ticks(1.0) + 6)
assert(t.ui(crewman, "strip") == nil, "walking out of reach closes the strip panel")

print(
    "strip: drag opens the wardrobe, the garment hits the deck, surgery follows; and dressing puts it back"
)
