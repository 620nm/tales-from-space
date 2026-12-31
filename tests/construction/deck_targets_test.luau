local ui_controls = require("@helpers/ui_controls")
local wire_tile = require("@helpers/wire_tile")

-- A pixel in a grating can select a protected support or bare turf.
t.world(
    [==[(
    name: "Deck targets",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base"), (component: "catwalk_floor_iron_open")])),
        'l': (composition: (substrate: Named("space"), components: [(component: "lattice")])),
        '_': (composition: ()),
    },
    levels: [(
        rows: ["...", "g.l", "..."],
        structures: [(1, 1, "player_spawn")],
        items: [(1, 0, "crowbar"), (1, 2, "decal_painter")],
    )],
    roof: [
        "...",
        ".._",
        "...",
    ],
    environment: (gravity_m_s2: Exact(9.80665)),
)]==],
    7
)
local player = t.join()
t.tick()
t.click(player, 1, 0, assert(t.target_at(player, 1, 0, "crowbar")))
t.run_ticks(2)
assert(t.hands(player).held == "crowbar")

-- The open frame discloses the plating for Examine but denies tool access.
local base = assert(t.component_instance(0, 1, "station_base"))
local grid = assert(t.component_instance(0, 1, "catwalk_floor_iron_open"))
local hints = t.action_hints(player, { Component = { tile = wire_tile.at(0, 1), instance = base } })
assert(#hints == 1 and hints[1].gesture == "shift_primary", "protected plating offers only Examine")
local refused = #t.ledger_rows("ActionRowRefused")
t.click_component(player, 0, 1, base)
t.run_ticks(2)
assert(#t.ledger_rows("ActionRowRefused") == refused, "cover access precedes the deck selector")
assert(t.component_instance(0, 1, "catwalk_floor_iron_open") == grid, "the support click cannot pry the catwalk frame")
t.click_component(player, 0, 1, grid)
t.run_ticks(2)
assert(t.component_instance(0, 1, "catwalk_floor_iron_open") == nil, "the open catwalk frame itself pries up")
assert(t.component_instance(0, 1, "station_base") == base, "the base stays in place")

t.swap_hands(player)
t.click(player, 1, 2, assert(t.target_at(player, 1, 2, "decal_painter")))
t.run_ticks(2)
assert(t.hands(player).held == "decal_painter")
t.use_self(player)
t.tick()
ui_controls.press(player, "/dial/mode/1")
t.run_ticks(2)
assert(assert(t.composition(2, 1)).substrate == "space")
t.click_turf(player, 2, 1)
t.run_ticks(2)
assert(table.find(t.messages(player), "There is no marking here to scrub off."), "erase mode answers a gap in the lattice")
