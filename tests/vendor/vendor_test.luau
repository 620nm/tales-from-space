local composition = require("@helpers/composition")

-- The vending machine: dense on bump, opens its shelf document on click,
-- dispenses on act('vend') as a PLAYER-attributed action, and a closed
-- window disarms acts. (Port of the Rust m4 vendor test.)
local ui_controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "canteen",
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
            structures: [(1, 1, "player_spawn"), (1, 2, "apc")],
            machines: [(2, 1, "vendor")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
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

-- Dense: you can't walk through it, and bumping fires move.bump.
t.move(p, "east")
t.tick()
local x, y = t.pos(p)
assert(x == 1 and y == 1, "vending machines are solid")
local msgs = table.concat(t.messages(p), "\n")
assert(msgs:find("wobbles", 1, true), "move.bump fired: " .. msgs)

-- Click it: the machine's content-authored clean-room shelf opens.
composition.click_deck(p, 2, 1)
t.tick()
local missed = t.last_ui(p)
assert(missed == nil, "a target-less transparent-pixel click is only ground")

t.click(p, 2, 1, assert(t.target_at(p, 2, 1)))
t.tick()
local raw, pushes = t.last_ui(p)
assert(raw, "clicking the machine opens its window")
local ui = ui_controls.record(t.ui(p))
assert(ui.document == "script", "the pack-authored shelf script document")
local data = ui_controls.record(ui.data)
assert(data.kind == "shelf", "the pack shelf view")
assert(
    data.notice == "Robust! Refreshing! Occasionally fermented!",
    "the shelf wears the content-authored notice"
)
local product = ui_controls.rows(data.products)[1]
assert(product.item == "cola", "cola heads the product list")
assert(product.sprite == "cola", "the shelf names cola's atlas sprite")
assert(product.stock == 99, "the product row carries its live stock")

-- act('vend') dispenses; the ledger names the machine's script triggered by the buyer.
assert(t.count_items("cola") == 0)
local spawned_before = #t.ledger_rows("ItemSpawned")
ui_controls.vend(p, "cola")
t.tick()
assert(t.count_items("cola") == 1, "act('vend') dispenses")
local sounds = table.concat(t.sounds(p), "\n")
assert(sounds:find("vend", 1, true), "the vend clunk played")
local _, after = t.last_ui(p)
assert(after > pushes, "the window got fresh state")
local updated_data = ui_controls.record(ui_controls.record(t.ui(p)).data)
assert(
    ui_controls.rows(updated_data.products)[1].stock == 98,
    "space_station depletes finite vendor stock"
)

-- Pack UI act spawns via the vendor script with causal player attribution.
local spawned = t.ledger_rows("ItemSpawned")
local row = assert(spawned[spawned_before + 1], "cola spawned row")
local actor = row.actor
assert(
    #spawned == spawned_before + 1 and row.proto == "cola" and actor.kind == "script",
    "UI acts attribute the vendor script"
)
assert(actor.triggered_by ~= nil, "and name the buyer who triggered it")
assert(t.ledger_has("ItemSpawned", "cola", "vendor"), "and grep finds the script too")

-- Closing the window disarms acts.
t.ui_close(p)
assert(not ui_controls.has_product(p, "cola"), "closing removes the shelf control")
t.tick()
assert(t.count_items("cola") == 1, "no window, no vending")

-- Under free_build, the same shelf dispenses without depleting finite stock.
t.world(
    [==[(
    name: "canteen sandbox",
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
            structures: [(1, 1, "player_spawn"), (1, 2, "apc")],
            machines: [(2, 1, "vendor")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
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
    7,
    "free_build"
)
local sandbox_p = t.join()
t.tick()
t.click(sandbox_p, 2, 1, assert(t.target_at(sandbox_p, 2, 1)))
t.tick()
ui_controls.vend(sandbox_p, "cola")
t.tick()
assert(t.count_items("cola") == 1, "free_build still dispenses cola")
local sandbox_data = ui_controls.record(ui_controls.record(t.ui(sandbox_p)).data)
assert(
    ui_controls.rows(sandbox_data.products)[1].stock == 99,
    "free_build keeps shelf stock infinite"
)

-- Over non-standable space turf, spawn refuses at apply time: no item mints,
-- no vend sound plays, and finite stock is NOT burned.
t.world(
    [==[(
    name: "breached canteen",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "#####",
                "#o .#",
                "#..g#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (1, 2, "apc")],
            machines: [(2, 1, "vendor")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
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
        ".._..",
        ".....",
        ".....",
    ],
)]==],
    7
)
local breach_p = t.join()
t.tick()
t.click(breach_p, 2, 1, assert(t.target_at(breach_p, 2, 1)))
t.tick()
local _ = t.sounds(breach_p)
ui_controls.vend(breach_p, "cola")
t.tick()
assert(t.count_items("cola") == 0, "failed spawn on space turf mints nothing")
local breach_sounds = table.concat(t.sounds(breach_p), "\n")
assert(not breach_sounds:find("vend", 1, true), "failed spawn plays no vend sound")
t.ui_close(breach_p)
t.tick()
t.click(breach_p, 2, 1, assert(t.target_at(breach_p, 2, 1)))
t.tick()
local breach_data = ui_controls.record(ui_controls.record(t.ui(breach_p)).data)
assert(
    ui_controls.rows(breach_data.products)[1].stock == 99,
    "failed spawn over space leaves finite stock intact"
)
