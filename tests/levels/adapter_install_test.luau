-- A deck fitting preflights all eight conduit lanes as one item placement.
-- A power cable blocks the first attempt; the same Hatch stays in hand and
-- installs on the next clear tile, facing the builder to the west.
local conduit_channels = require("@helpers/conduit_channels")
local deck = require("@helpers/deck_adapter")
local rpd = require("@helpers/rpd")
local wire_tile = require("@helpers/wire_tile")

local function part(player: number, x: number, y: number, sprite: string): SpecSeenCompositionRow?
    for _, row in t.seen_composition(player, x, y) do
        if row.kind == "conduit" and row.appearance and row.sprite == sprite then
            return row
        end
    end
    return nil
end

local function check_tint(player: number, x: number, y: number, sprite: string, color: string): ()
    local row = assert(part(player, x, y, sprite), "missing " .. sprite)
    assert(row.color == color, sprite .. " should be " .. color .. ", got " .. tostring(row.color))
end

local function offers_hatch(builder: number, x: number, y: number): boolean
    local base = assert(t.component_instance(x, y, "station_base"))
    local target = { Component = { tile = wire_tile.at(x, y), instance = base } }
    for _, action in t.action_hints(builder, target) do
        if action.id == "fit_deck_hatch" and action.available then
            return true
        end
    end
    return false
end

t.world(
    [==[(
    name: "deck fitting placement",
    needs: ["gravity"],
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: ["######", "#....#", "#....#", "#....#", "######"],
            structures: [(2, 3, "player_spawn")],
            items: [(2, 3, "deck_hatch"), (2, 3, "pipe_painter")],
            conduits: [
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 4),
                (x: 2, y: 3, conduit: "pipe", channel: "l5", kind: "standard", facing: 4, paint: Some("dark")),
            ],
        ),
    ],
    roof: ["......", "......", "......", "......", "......"],
)]==],
    7
)

local builder = t.join()
t.tick()
local fitting = assert(t.target_at(builder, 2, 3, "deck_hatch"), "the Hatch is on the deck")
t.click(builder, 2, 3, fitting)
t.run_ticks(2)
assert(t.hands(builder).held == "deck_hatch", "the builder holds the Hatch")

-- The occupied lane is power/l2, while the canonical click is pipe/l1.
-- A partial pipe-only placement would leave a broken fitting, so prove that
-- none of its other seven members appears on the refused tile.
local blocker = assert(t.conduit_instance(2, 2, "power", "l2"))
assert(not offers_hatch(builder, 2, 2), "the occupied power slot rules out a Hatch")
assert(offers_hatch(builder, 3, 3), "the exposed, empty deck offers the Hatch")
local starts_before = #t.ledger_rows("DoAfterStarted")
t.click_tile(builder, 2, 2)
t.run_ticks(2)
assert(t.hands(builder).held == "deck_hatch", "the refused attempt keeps its fitting")
assert(table.find(t.messages(builder), "You cannot install that here."), "the builder hears why placement failed")
assert(t.conduit_instance(2, 2, "power", "l2") == blocker, "the other lane stays untouched")
for _, member in deck.members do
    if member.conduit == "power" and member.channel == "l2" then
        continue
    end
    assert(
        t.conduit_instance(2, 2, member.conduit, member.channel) == nil,
        "the refusal leaves " .. member.conduit .. " " .. member.channel .. " unplaced"
    )
end
assert(
    #t.ledger_rows("DoAfterStarted") == starts_before,
    "the occupied different lane refuses before fitting work starts"
)

-- The same item now fits on a clear tile to the builder's east.
t.click_tile(builder, 3, 3)
t.run_seconds(1.2)
assert(t.hands(builder).held == nil, "the successful placement consumes the Hatch")
for _, member in deck.members do
    assert(
        t.conduit_instance(3, 3, member.conduit, member.channel) ~= nil,
        "one fitting places " .. member.conduit .. " " .. member.channel
    )
end
assert(t.conduit_instance(2, 2, "power", "l2") == blocker, "the refusal did not move the cable")

-- Only the two connected branches draw. Both select the same fitting.
local primary = assert(t.conduit_instance(3, 3, "pipe", "l1"))
local seen: { [number]: string } = {}
local ranks: { [number]: number } = {}
for _, row in t.seen_composition(builder, 3, 3) do
    if row.kind == "conduit" then
        assert(row.instance == primary and row.appearance and row.pickable, "one fitting target")
        seen[row.part] = row.sprite
        ranks[row.part] = row.visual_rank
    end
end
assert(seen[0] == "deck_hatch_housing", "the Hatch sits behind its runs")
assert(seen[1] == "deck_hatch_pipe_5_w", "the fifth pipe faces west")
check_tint(builder, 3, 3, "deck_hatch_pipe_5_w", "#55585C")
assert(seen[8] == "deck_hatch_cable_1_w", "the mouth faces the builder to the west")
assert(seen[9] == "deck_hatch_hinges", "the hardware sits above its runs")
assert(seen[10] == "deck_hatch_housing_top" and seen[19] == "deck_hatch_hinges_top", "the lid and hinges overhang together")
assert(ranks[10] == ranks[19] and ranks[10] > ranks[0], "only the overhang rises above the subfloor")
for index = 2, 7 do
    assert(seen[index] == nil, "disconnected branches are absent")
end

t.click(builder, 2, 3, assert(t.target_at(builder, 2, 3, "pipe_painter")))
t.run_ticks(2)
t.click_conduit(builder, 3, 3, primary)
t.run_ticks(2)
assert(table.find(t.messages(builder), "That fitting takes no paint."), "the painter identifies the fitting")
assert(not t.ledger_has("ConduitPainted"), "the shared target cannot repaint a single channel")

-- Repaint just the pipe underfoot and read the next appearance delta.
local feed = assert(t.conduit_instance(2, 3, "pipe", "l5"))
t.use_self(builder)
t.run_ticks(2)
t.click_conduit(builder, 2, 3, feed)
t.run_ticks(2)
assert(t.conduit_paint(2, 3, feed) == "green", "the painter changes the ordinary run")
check_tint(builder, 2, 3, "pipe_l5_4", "#50BE5F")
check_tint(builder, 3, 3, "deck_hatch_pipe_5_w", "#50BE5F")
local drop = assert(t.conduit_instance(3, 3, "pipe", "l5"))
assert(t.conduit_paint(3, 3, drop) == nil, "the fitting has no stored paint")

-- One RPD click installs a shared vertical fitting. The selected layer and
-- paint do not split or tint its five pipe and three power lanes; Auto faces
-- the builder (west of the tile, so the fitting mouth faces west).
t.world(
    [==[(
    name: "rpd deck spine",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [(1, 2, "rpd")],
            conduits: [
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 4),
                (x: 2, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 4, paint: Some("orange")),
                (x: 3, y: 1, conduit: "pipe", channel: "l5", kind: "standard", facing: 8, paint: Some("dark")),
                (x: 3, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 8, paint: Some("blue")),
                (x: 3, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 8, paint: Some("red")),
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 2),
            ],
        ),
    ],
    roof: [".......", ".......", ".......", "......."],
)]==],
    7
)

local spine = t.join()
t.tick()
t.click(spine, 1, 2, assert(t.target_at(spine, 1, 2, "rpd")))
t.run_ticks(2)
t.use_self(spine)
t.tick()
rpd.set(spine, "recipe", rpd.pick(spine, "recipe", "Deck Spine (Up)"))
rpd.set(spine, "layer", rpd.pick(spine, "layer", "5"))
rpd.set(spine, "paint", rpd.pick(spine, "paint", "red"))
assert(
    rpd.shows(spine, "layer") == "5" and rpd.shows(spine, "paint") == "red",
    "other dial selections remain set"
)
t.click_tile(spine, 3, 2, -14, 14)
t.run_seconds(0.6)
assert(
    conduit_channels.at(3, 2, "pipe") == "l1,l2,l3,l4,l5",
    "the RPD Deck Spine carries every pipe lane"
)
assert(
    conduit_channels.at(3, 2, "power") == "l1,l2,l3",
    "the same fitting carries every power lane"
)
local spine_pipe = assert(t.conduit_instance(3, 2, "pipe", "l1"))
local spine_power = assert(t.conduit_instance(3, 2, "power", "l1"))
assert(t.conduit_paint(3, 2, spine_pipe) == nil, "the pipe lanes ignore the paint dial")
assert(t.conduit_paint(3, 2, spine_power) == nil, "the power lanes are unpainted too")

assert(part(spine, 3, 2, "deck_spine_cable_2_w"), "Auto faces the cable on the builder's side")
assert(part(spine, 3, 2, "deck_spine_cable_2_w_top"), "the connected cable continues up the Spine")
assert(not part(spine, 3, 2, "deck_spine_cable_1_w_top"), "disconnected cables have no overhang")
local tip = assert(part(spine, 3, 2, "deck_spine_copper_2_w"))
assert(tip.color == nil and tip.instance == spine_pipe, "bare copper is untinted and belongs to the fitting")
assert(not part(spine, 3, 2, "deck_spine_copper_1_w"), "a disconnected cable has no tip")
check_tint(spine, 3, 2, "deck_spine_pipe_4_w", "#DDA257")
check_tint(spine, 3, 2, "deck_spine_pipe_4_w_top", "#DDA257")

-- The only compatible run is north. Auto still faces the technician to the east.
t.click_tile(spine, 1, 2)
t.run_seconds(0.6)
for _, member in deck.members do
    assert(t.conduit_dirs(1, 2, member.conduit, member.channel) == 4, "every mouth faces the builder")
end
assert(t.conduit_joined(1, 2, "pipe", "l3") == 0, "a nearby pipe cannot turn the Spine")

-- An explicit compass choice overrides the builder standing south of the Hatch.
rpd.set(spine, "recipe", rpd.pick(spine, "recipe", "Deck Hatch (Down)"))
rpd.set(spine, "facing", rpd.pick(spine, "facing", "East"))
t.click_tile(spine, 2, 1)
t.run_seconds(0.6)
check_tint(spine, 2, 1, "deck_hatch_pipe_5_e", "#55585C")
check_tint(spine, 2, 1, "deck_hatch_pipe_4_e", "#5491E8")
check_tint(spine, 2, 1, "deck_hatch_pipe_2_e", "#F04137")
