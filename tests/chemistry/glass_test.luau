-- Windows, both directions. Putting glass in is quick; getting it out
-- is not, and getting REINFORCED glass out is a five-tool job -- tg's
-- asymmetry, kept on purpose. Grilles and glazed panes are turf composition
-- components; partial disassembly stages sit over the retained grille until
-- pried or unbolted free. Every step here is a click a person could make,
-- from a tile they could stand on.
--
-- The room is deliberately 3x3 with the builder in the middle, so all
-- eight neighbors are within REACH and nobody has to walk.
local composition = require("@helpers/composition")
local ui_controls = require("@helpers/ui_controls")

local ROOM = [==[(
    name: "glazing",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [
                (1, 1, "rod"),
                (3, 1, "glass"),
                (1, 3, "screwdriver"),
                (3, 3, "crowbar"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==]

-- Empty the active hand, then take what is on that tile. A click while
-- holding a material BUILDS and one while holding a tool USES, so the
-- hand has to be empty first.
local function take(p: number, x: number, y: number, id: string?)
    if t.hands(p).held ~= nil then
        t.drop(p)
        t.run_ticks(2)
    end
    local target = assert(t.target_at(p, x, y, id), "missing item at " .. x .. "," .. y)
    t.click(p, x, y, target)
    t.run_ticks(2)
end

local function assert_pane_sprites(p: number, x: number, y: number, pane_sprite: string)
    local sprites = composition.seen_sprites(p, x, y).components
    local grille_at: number? = nil
    local pane_at: number? = nil
    for i, sprite in sprites do
        if sprite == "grille" then
            grille_at = i
        elseif sprite == pane_sprite then
            pane_at = i
        end
    end
    assert(
        grille_at ~= nil and pane_at ~= nil and grille_at < pane_at,
        string.format(
            "expected grille beneath %s at (%d,%d), saw [%s]",
            pane_sprite,
            x,
            y,
            table.concat(sprites, ", ")
        )
    )
end

t.world(ROOM, 7)
local p = t.join()
t.tick()

-- Two rods weave a grille component fastened to the deck, as tg's is.
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "rod")))
t.run_ticks(2)
ui_controls.build(p, "rod", "grille", 2, 1)
t.run_seconds(1.5)
assert(t.ledger_has("StructureStep", "grille", "built"), "the grille stands")
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille" }),
    "grille is a turf component, got " .. composition.describe(2, 1)
)

-- Two seconds to fit a pane onto the glazing layer above the grille.
take(p, 3, 1)
t.click_tile(p, 2, 1)
t.run_seconds(2.5)
assert(
    t.ledger_has("StructureStep", "grille", "add_component:window_pane"),
    "the pane went in"
)
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille", "window_pane" }),
    "pane sits over the grille, got " .. composition.describe(2, 1)
)
assert_pane_sprites(p, 2, 1, "window-0")

-- Load both hands, so the pane can be worked without putting a tool
-- down between rungs (a dropped tool lands underfoot, not back where
-- it came from).
take(p, 1, 3) -- screwdriver, active hand
t.swap_hands(p)
t.run_ticks(2)
take(p, 3, 3) -- crowbar, other hand
t.run_ticks(2)

-- Fourteen seconds to get it back out, and a crowbar alone will not touch
-- either the sealed pane or the floor tiles underneath it.
t.click_tile(p, 2, 1)
t.run_ticks(4)
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille", "window_pane" }),
    "a crowbar on a sealed pane changes nothing"
)
assert(t.structure_at(2, 1) == nil, "no unsealed frame spawned from a crowbar")

t.swap_hands(p) -- screwdriver
t.run_ticks(2)
t.click_tile(p, 2, 1)
t.run_seconds(4.5)
assert(t.ledger_has("StructureStep", "window_pane", "remove_component"), "unscrewed")
local unsealed = assert(t.structure_at(2, 1), "unsealed pane frame stands over the grille")
assert(unsealed.id == "window_pane_unsealed" and unsealed.state == "unsealed", "frame is unsealed")
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille" }),
    "the grille stays bolted beneath the unsealed pane"
)

t.swap_hands(p) -- crowbar
t.run_ticks(2)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "window_pane_unsealed")))
t.run_seconds(10.5)
assert(t.ledger_has("StructureStep", "window_pane_unsealed", "gone"), "the pane came out")
assert(t.structure_at(2, 1) == nil, "the disassembly frame is gone")
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille" }),
    "leaving the bolted grille intact"
)
assert(t.count_items("glass") > 0, "and the sheets came back")

-- Clear the yielded glass sheets off (2, 1) before unfastening the grille into
-- a dense `grille_unbolted` structure, which requires a clear tile.
t.drop(p) -- drop crowbar at (2, 2)
t.run_ticks(2)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "glass")))
t.run_ticks(2)
assert(t.hands(p).held == "glass", "recovered glass sheets picked up off the grille")
t.drop(p) -- drop recovered glass at (2, 2)
t.run_ticks(2)

-- Unfastening the bare grille leaves a loose, draggable `grille_unbolted`
-- structure that accepts no glazing sheets.
t.swap_hands(p) -- screwdriver
t.run_ticks(2)
t.click_tile(p, 2, 1)
t.run_ticks(4)
assert(t.ledger_has("StructureStep", "grille", "remove_component"), "it came loose")
local loose = assert(t.structure_at(2, 1), "unbolted grille stands loose")
assert(loose.id == "grille_unbolted" and loose.state == "unbolted", "loose grille state")
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles" }),
    "grille component removed when unbolted"
)

-- ---------------------------------------------------------------
-- Reinforced: five tools and thirty seconds, against two to fit it.
-- Each tool is used exactly once, in order, so a plain drop suffices.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "reinforced",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [
                (1, 1, "rod"),
                (3, 1, "rglass"),
                (1, 2, "welder"),
                (3, 2, "screwdriver"),
                (1, 3, "crowbar"),
                (2, 3, "wirecutters"),
                (3, 3, "wrench"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

p = t.join()
t.tick()
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "rod")))
t.run_ticks(2)
ui_controls.build(p, "rod", "grille", 2, 1)
t.run_seconds(1.5)

take(p, 3, 1) -- reinforced sheets
t.click_tile(p, 2, 1)
t.run_seconds(2.5)
assert(
    t.ledger_has("StructureStep", "grille", "add_component:reinforced_window_pane"),
    "bolted in"
)
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille", "reinforced_window_pane" }),
    "reinforced pane installed"
)

-- Every rung, in order: welder 15 s, screwdriver 5 s, crowbar 4 s,
-- cutters 2 s, wrench 4 s. Thirty seconds, against two to put it in --
-- which is the entire reason to spend the extra sheet.
take(p, 1, 2) -- welder: heat the security screws
t.use_self(p)
t.tick()
t.click_tile(p, 2, 1)
t.run_seconds(15.5)
assert(
    t.ledger_has("StructureStep", "reinforced_window_pane", "remove_component"),
    "screws glowing"
)
local frame = assert(t.structure_at(2, 1), "reinforced disassembly frame stands")
assert(frame.id == "reinforced_window_frame" and frame.state == "heated", "frame starts heated")

take(p, 3, 2) -- screwdriver
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "reinforced_window_frame")))
t.run_seconds(5.5)
assert(t.ledger_has("StructureStep", "reinforced_window_frame", "unscrewed"), "screws out")

take(p, 1, 3) -- crowbar
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "reinforced_window_frame")))
t.run_seconds(4.5)
assert(t.ledger_has("StructureStep", "reinforced_window_frame", "popped"), "panel popped")

take(p, 2, 3) -- wirecutters
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "reinforced_window_frame")))
t.run_seconds(2.5)
assert(t.ledger_has("StructureStep", "reinforced_window_frame", "cut"), "bars cut")

take(p, 3, 3) -- wrench
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "reinforced_window_frame")))
t.run_seconds(4.5)
assert(t.count_items("rglass") > 0, "the reinforced sheets came back")
assert(t.structure_at(2, 1) == nil, "frame removed")
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille" }),
    "an empty grille remains"
)

-- ---------------------------------------------------------------
-- Lead glass and reinforced lead glass: mount as glazing components
-- over `grille` and recover sheets back to the bolted grille.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "lead glazing",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#.g.#",
                "#...#",
                "#.g.#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn"),
            ],
            items: [
                (1, 1, "lead_glass"),
                (3, 1, "reinforced_lead_glass"),
                (1, 2, "welder"),
                (3, 2, "screwdriver"),
                (1, 3, "crowbar"),
                (2, 2, "wirecutters"),
                (3, 3, "wrench"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

p = t.join()
t.tick()

take(p, 1, 1, "lead_glass")
t.click_tile(p, 2, 1)
t.run_seconds(2.5)
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille", "lead_window_pane" }),
    "lead glass adds lead_window_pane"
)
assert_pane_sprites(p, 2, 1, "lead_window-0")

-- A crowbar does not unseal or bypass the lead glass pane.
take(p, 1, 3, "crowbar")
t.click_tile(p, 2, 1)
t.run_ticks(4)
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille", "lead_window_pane" }),
    "crowbar leaves sealed lead pane and underlying floor untouched"
)

take(p, 3, 2, "screwdriver")
t.click_tile(p, 2, 1)
t.run_seconds(4.5)
local lead_unsealed = assert(t.structure_at(2, 1), "lead glass unfastened")
assert(lead_unsealed.id == "lead_window_pane_unsealed" and lead_unsealed.state == "unsealed")

take(p, 2, 2, "crowbar")
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "lead_window_pane_unsealed")))
t.run_seconds(10.5)
assert(t.structure_at(2, 1) == nil, "lead glass unsealed frame removed")
assert(
    composition.matches(2, 1, { "station_base", "floor_tiles", "grille" }),
    "prying leaves a bolted grille"
)
assert(t.item_at(2, 1, "lead_glass") ~= nil, "lead_glass sheets recovered")

take(p, 3, 1, "reinforced_lead_glass")
t.click_tile(p, 2, 3)
t.run_seconds(2.5)
assert(
    composition.matches(
        2,
        3,
        { "station_base", "floor_tiles", "grille", "reinforced_lead_window_pane" }
    ),
    "reinforced lead glass adds reinforced_lead_window_pane"
)
assert_pane_sprites(p, 2, 3, "rlead_window-0")

take(p, 1, 2, "welder")
t.use_self(p)
t.tick()
t.click_tile(p, 2, 3)
t.run_seconds(15.5)
local rlead_frame = assert(t.structure_at(2, 3), "reinforced lead frame stands")
assert(rlead_frame.id == "reinforced_lead_window_frame" and rlead_frame.state == "heated")

take(p, 2, 2, "screwdriver")
t.click(p, 2, 3, assert(t.target_at(p, 2, 3, "reinforced_lead_window_frame")))
t.run_seconds(5.5)
take(p, 2, 2, "crowbar")
t.click(p, 2, 3, assert(t.target_at(p, 2, 3, "reinforced_lead_window_frame")))
t.run_seconds(4.5)
take(p, 2, 2, "wirecutters")
t.click(p, 2, 3, assert(t.target_at(p, 2, 3, "reinforced_lead_window_frame")))
t.run_seconds(2.5)
take(p, 3, 3, "wrench")
t.click(p, 2, 3, assert(t.target_at(p, 2, 3, "reinforced_lead_window_frame")))
t.run_seconds(4.5)
assert(t.structure_at(2, 3) == nil, "five-tool ladder removes the frame")
assert(
    composition.matches(2, 3, { "station_base", "floor_tiles", "grille" }),
    "five-tool ladder leaves a bolted grille"
)
assert(t.item_at(2, 3, "reinforced_lead_glass") ~= nil, "reinforced_lead_glass sheets recovered")

-- ---------------------------------------------------------------
-- Full-tile panes in a row join as one window across clear,
-- reinforced, lead, and reinforced lead glass; removing and
-- restoring the middle pane updates both ends automatically.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "window smoothing row",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'c': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille"), (component: "window_pane")])),
        'l': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille"), (component: "lead_window_pane")])),
        'r': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille"), (component: "reinforced_lead_window_pane")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#clr#",
                "#...#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn"),
            ],
            items: [
                (1, 2, "screwdriver"),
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

p = t.join()
t.tick()

-- tg's junction bits: east 4, west 8 (code/__DEFINES/icon_smoothing.dm).
assert_pane_sprites(p, 1, 1, "window-4")
assert_pane_sprites(p, 2, 1, "lead_window-12")
assert_pane_sprites(p, 3, 1, "rlead_window-8")

-- Unsealing the middle pane removes its turf component so both ends stand alone.
take(p, 1, 2, "screwdriver")
t.click_tile(p, 2, 1)
t.run_seconds(4.5)
assert(assert(t.structure_at(2, 1)).id == "lead_window_pane_unsealed", "middle pane unsealed")
assert_pane_sprites(p, 1, 1, "window-0")
assert_pane_sprites(p, 3, 1, "rlead_window-0")

-- Fastening the middle pane back restores the joined row.
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "lead_window_pane_unsealed")))
t.run_seconds(4.5)
assert(t.structure_at(2, 1) == nil, "middle pane resealed into turf")
assert_pane_sprites(p, 1, 1, "window-4")
assert_pane_sprites(p, 2, 1, "lead_window-12")
assert_pane_sprites(p, 3, 1, "rlead_window-8")
