-- Unbolted metal grilles bolt into `grille` turf components only over deck
-- plating (`station_base`, including plated floor covers); open space,
-- lattice, catwalks, and glass floors refuse fastening.
local composition = require("@helpers/composition")

t.world(
    [==[(
    name: "grille unbolted deck guard",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'p': (composition: (components: [(component: "station_base")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille")])),
        's': (composition: (substrate: Named("space"))),
        'l': (composition: (substrate: Named("space"), components: [(component: "lattice")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "catwalk")])),
        'G': (composition: (substrate: Named("space"), components: [(component: "glass_floor")])),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "######",
                "#slcG#",
                "#....#",
                "#prg.#",
                "######",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (1, 1, "grille_unbolted", "unbolted"),
                (2, 1, "grille_unbolted", "unbolted"),
                (3, 1, "grille_unbolted", "unbolted"),
                (4, 1, "grille_unbolted", "unbolted"),
                (1, 3, "grille_unbolted", "unbolted"),
                (2, 3, "grille_unbolted", "unbolted"),
            ],
            items: [
                (2, 2, "screwdriver"),
            ],
        ),
    ],
    roof: [
        "......",
        ".___..",
        "......",
        "......",
        "......",
    ],
)]==],
    7
)

local p = t.join()
t.tick()

t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "screwdriver")))
t.run_ticks(2)
assert(t.hands(p).held == "screwdriver", "screwdriver in hand")

local function assert_refused(x: number, y: number, kind: string): ()
    local target = assert(t.target_at(p, x, y, "grille_unbolted"), "unbolted grille on " .. kind)
    t.click(p, x, y, target)
    t.run_ticks(2)
    assert(t.component_instance(x, y, "grille") == nil, kind .. " refuses bolting a grille")
    local still = t.structure_at(x, y)
    assert(still ~= nil and still.id == "grille_unbolted", kind .. " leaves grille_unbolted loose")
end

-- Non-deck tiles adjacent to (2, 2): open space, lattice, and catwalk.
assert_refused(1, 1, "space")
assert_refused(2, 1, "lattice")
assert_refused(3, 1, "catwalk")

-- Plated tiles adjacent to (2, 2): bare plating, reinforced floor, and tiled floor.
t.click(p, 1, 3, assert(t.target_at(p, 1, 3, "grille_unbolted")))
t.run_ticks(2)
assert(
    composition.matches(1, 3, { "station_base", "grille" }),
    "bare plating accepts bolting grille_unbolted"
)
assert(t.structure_at(1, 3) == nil, "bolted grille consumes grille_unbolted on bare plating")

t.click(p, 2, 3, assert(t.target_at(p, 2, 3, "grille_unbolted")))
t.run_ticks(2)
assert(
    composition.matches(2, 3, { "station_base", "reinforcement", "grille" }),
    "reinforced floor accepts bolting grille_unbolted"
)
assert(t.structure_at(2, 3) == nil, "bolted grille consumes grille_unbolted on reinforced floor")

-- Unbolting a grille on tiled floor leaves grille_unbolted, which bolts right back down.
t.click_tile(p, 3, 3)
t.run_ticks(2)
assert(t.component_instance(3, 3, "grille") == nil, "screwdriver unfastens grille on tiled floor")
local unbolted = assert(t.target_at(p, 3, 3, "grille_unbolted"), "unbolted grille stands on tiled floor")
t.click(p, 3, 3, unbolted)
t.run_ticks(2)
assert(
    composition.matches(3, 3, { "station_base", "floor_tiles", "grille" }),
    "tiled floor accepts re-bolting grille_unbolted"
)
assert(t.structure_at(3, 3) == nil, "re-bolted grille consumes grille_unbolted on tiled floor")

-- Step east to (3, 2) to reach glass_floor at (4, 1).
t.move(p, "east")
t.run_ticks(5)
assert_refused(4, 1, "glass_floor")
assert(#t.ledger_rows("script_error") == 0, "no script errors during grille bolting checks")
