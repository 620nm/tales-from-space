local wire_tile = require("@helpers/wire_tile")

-- A pixel in a grating can select a protected support or bare turf.
t.world(
    [==[(
    name: "Deck targets",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base"), (component: "grid_cover")])),
        'l': (composition: (substrate: Named("space"), components: [(component: "lattice")])),
        '_': (composition: ()),
    },
    levels: [(
        rows: ["...", "g.l", "..."],
        structures: [(1, 1, "player_spawn")],
        items: [(1, 0, "crowbar"), (1, 2, "decal_eraser")],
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

-- The mesh discloses the plating for Examine but denies tool access.
local base = assert(t.component_instance(0, 1, "station_base"))
local grid = assert(t.component_instance(0, 1, "grid_cover"))
local hints = t.action_hints(player, { Component = { tile = wire_tile.at(0, 1), instance = base } })
assert(#hints == 1 and hints[1].gesture == "shift_primary", "protected plating offers only Examine")
local refused = #t.ledger_rows("ActionRowRefused")
t.click_component(player, 0, 1, base)
t.run_ticks(2)
assert(#t.ledger_rows("ActionRowRefused") == refused, "cover access precedes the deck selector")
assert(t.component_instance(0, 1, "grid_cover") == grid, "the support click cannot pry the grid")
t.click_component(player, 0, 1, grid)
t.run_ticks(2)
assert(t.component_instance(0, 1, "grid_cover") == nil, "the grid itself pries up")
assert(t.component_instance(0, 1, "station_base") == base, "the base stays in place")

t.swap_hands(player)
t.click(player, 1, 2, assert(t.target_at(player, 1, 2, "decal_eraser")))
t.run_ticks(2)
assert(t.hands(player).held == "decal_eraser")
assert(assert(t.composition(2, 1)).substrate == "space")
t.click_turf(player, 2, 1)
t.run_ticks(2)
assert(table.find(t.messages(player), "There is no marking here to scrub off."), "the eraser answers a gap in the lattice")
