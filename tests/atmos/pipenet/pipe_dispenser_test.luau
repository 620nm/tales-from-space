-- The pipe dispenser: free fittings onto its own tile, one per second,
-- and a bin for the ones you did not need.
--
-- It is the same engine machine the softdrinks vendor is — the window,
-- the act, the hostile-ref refusal are all shared — so what this spec
-- is actually about is the three things a DISPENSER does that a vendor
-- does not: it stocks the atmospherics kit, it waits a second between
-- handouts, and it swallows what it handed out.

local ui_controls = require("@helpers/ui_controls")
local text = ui_controls.text

local function said(p, line)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

local function on_tile(x, y, id)
    for _, item in ipairs(t.items_at(x, y)) do
        if item == id then
            return true
        end
    end
    return false
end

t.world(
    [==[(
    name: "atmos bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#####",
                "#o..#",
                "#a.g#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (1, 2, "apn")],
            items: [(1, 1, "wrench")],
            machines: [(2, 1, "pipe_dispenser")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local p = t.join()
t.tick()

-- ---- the window ----
t.click(p, 2, 1, assert(t.target_at(p, 2, 1)))
t.tick()
local ui = ui_controls.state(p)
assert(ui, "clicking the dispenser opens its window")
assert(ui.document == "script", "the shared shelf script document")
local data = ui_controls.record(ui.data)
assert(data.kind == "shelf", "the pack shelf view")

-- tg's recipe categories, by tg's own names
-- (code/_globalvars/lists/pipe_recipes.dm). All four are stocked now
-- that the plate heat exchanger exists — a tab exists exactly when
-- something on it does.
local shelf: { [string]: ui_controls.Record } = {}
local cats: { [string]: boolean } = {}
for _, rec in ipairs(ui_controls.rows(data.products)) do
    shelf[ui_controls.text(rec.item)] = rec
    cats[ui_controls.text(rec.category)] = true
end
assert(cats.Pipes and cats.Binary and cats.Devices, "three of tg's four categories")
assert(cats["Heat Exchange"], "and the fourth, now that a plate lives on it")
assert(shelf.pump_fitting.category == "Binary", "a pump is binary")
assert(text(shelf.pump_fitting.label) == "Pump", "listed by the MACHINE's name")
assert(shelf.pipe_meter.category == "Devices", "the meter is a device")
assert(shelf.mixer_flipped_fitting, "both mirror images are on the shelf")
assert(shelf.pipe.category == "Pipes", "and plain pipe leads")
-- The two vents, which are the commonest thing an engineer comes here
-- for: every room the crew stands in wants one, and both are ordinary
-- fittings you carry away and bolt down.
assert(
    text(shelf.vent_fitting.label) == "Air Vent",
    "a vent is stocked like any other machine"
)
assert(shelf.vent_fitting.category == "Devices", "on the shelf with the other room devices")
assert(
    text(shelf.passive_vent_fitting.label) == "Passive Vent",
    "and so is its unpowered twin"
)
assert(
    text(shelf.floor_drain_fitting.label) == "Floor Drain",
    "the deck's plumbing is on it too"
)
assert(
    text(shelf.scupper_fitting.label) == "Scupper",
    "and the fitting that hangs on a wall"
)
assert(text(shelf.sump_pump_fitting.label) == "Sump Pump", "and the powered one")
assert(shelf.cola == nil, "a pipe dispenser sells no softdrinks")

-- ---- it dispenses onto its OWN tile, free ----
--
-- tg's `new /obj/item/pipe(loc)` (pipe_dispenser.dm:209): out of the
-- machine, onto the machine. The buyer bends down for it.
assert(t.count_items("pump_fitting") == 0)
local spawned_before = #t.ledger_rows("ItemSpawned")
ui_controls.vend(p, "pump_fitting")
t.tick()
assert(t.count_items("pump_fitting") == 1, "the named fitting dispensed")
assert(on_tile(2, 1, "pump_fitting"), "onto the dispenser's tile, not the buyer's")
local spawned = t.ledger_rows("ItemSpawned")
local row = assert(spawned[spawned_before + 1], "pump_fitting spawned row")
local vend_actor = row.actor
assert(vend_actor.kind == "script", "UI act attributes the dispenser script")
assert(vend_actor.triggered_by ~= nil, "and names the buyer who triggered it")

-- ---- and then it waits ----
--
-- tg's `wait = world.time + 1 SECONDS` (pipe_dispenser.dm:213). Two
-- presses in the same breath are one fitting; the second press is not
-- queued, it is dropped, so the button is worth exactly as much to a
-- script as to a finger.
ui_controls.vend(p, "pump_fitting")
ui_controls.vend(p, "manual_valve_fitting")
t.tick()
assert(t.count_items("pump_fitting") == 1, "the second press inside the second is dropped")
assert(t.count_items("manual_valve_fitting") == 0, "and so is a press for something else")

t.run_seconds(1)
ui_controls.vend(p, "manual_valve_fitting")
t.tick()
assert(t.count_items("manual_valve_fitting") == 1, "a second later it hands out again")

-- NEGATIVE: the client is hostile. A ref this machine does not stock
-- mints nothing — not a fallback, and certainly not an arbitrary
-- prototype named by the payload.
t.run_seconds(1)
assert(not ui_controls.has_product(p, "id_captain"), "excluded product has no rendered control")
t.tick()
assert(t.count_items("id_captain") == 0, "no dispenser can be talked into minting an ID card")

-- ---- recycling: it takes back what it hands out ----
--
-- tg's `item_interaction` (pipe_dispenser.dm:154-160): the fitting is
-- deleted and nothing is refunded, because the machine never had stock
-- to return it to.
--
-- The tile has to be cleared first, and that is not a test artifact —
-- a dispenser drops its stock at its own feet, so a click on that tile
-- names the pile before it names the machine, exactly as it would in
-- tg. You pick your fittings up and then the machine is clickable.
t.ui_close(p)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "manual_valve_fitting")))
t.run_ticks(2)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "pump_fitting")))
t.run_ticks(2)
local hands = t.hands(p)
assert(hands.held == "manual_valve_fitting", "the valve fitting is in the working hand")
assert(hands[2] == "pump_fitting", "and the pump fitting in the other")
assert(#t.items_at(2, 1) == 0, "the dispenser's tile is clear again")

local _ = t.messages(p)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1)))
t.run_ticks(2)
assert(t.hands(p).held == nil, "the dispenser swallowed what was in the working hand")
assert(t.hands(p)[2] == "pump_fitting", "and left the other hand alone")
assert(#t.items_at(2, 1) == 0, "nothing was refunded onto the deck")
assert(
    said(p, "You put the manual valve fitting back into the dispenser."),
    "and said so, in the fitting's own name"
)
-- On the record, and the record names both halves: the machine's own
-- file did it, at the request of the crewman standing there.
assert(
    t.ledger_has("ItemConsumed", "manual_valve_fitting", "pipe_dispenser"),
    "a thing that stopped existing is on the record"
)
local eaten = t.ledger_rows("item_consumed")
assert(#eaten == 1, "one row, attributed to the machine")
local actor = eaten[1].actor
assert(actor.kind == "script", "the machine's script consumed it")
assert(actor.triggered_by, "and it names who asked")

-- NEGATIVE: it takes back its OWN kit and nothing else. A wrench is a
-- tool, not stock, and a machine that ate an engineer's wrench because
-- they clicked the wrong tile would be a griefing device.
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "wrench")))
t.run_ticks(2)
assert(t.hands(p).held == "wrench", "wrench in the working hand")
t.click(p, 2, 1, assert(t.target_at(p, 2, 1)))
t.run_ticks(2)
assert(t.hands(p).held == "wrench", "the dispenser does not deal in wrenches")
assert(not t.ledger_has("ItemConsumed", "wrench"), "and wrote no row about one")

-- Multi-player shared cooldown: a second buyer cannot bypass the dispenser's
-- 1-second cooldown by pressing vend on the next tick.
t.world(
    [==[(
    name: "shared dispenser bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#####",
                "#o..#",
                "#..g#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (3, 1, "player_spawn"), (1, 2, "apn")],
            machines: [(2, 1, "pipe_dispenser")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)
local buyer_a = t.join()
local buyer_b = t.join()
t.tick()
t.click(buyer_a, 2, 1, assert(t.target_at(buyer_a, 2, 1)))
t.click(buyer_b, 2, 1, assert(t.target_at(buyer_b, 2, 1)))
t.tick()

ui_controls.vend(buyer_a, "pipe")
t.tick()
assert(t.count_items("pipe") == 1, "first buyer gets one pipe")

ui_controls.vend(buyer_b, "pipe")
t.tick()
assert(t.count_items("pipe") == 1, "second buyer shares the machine's 1s cooldown")

t.run_seconds(1)
ui_controls.vend(buyer_b, "pipe")
t.tick()
assert(t.count_items("pipe") == 2, "once cooldown clears, second buyer can dispense")
