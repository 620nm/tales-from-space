-- Hostile NPC example: a possessable stalker_devil climbs the shared
-- prey_scent heatmap around a corner, acquires a living conscious human,
-- and deals brute damage through its attack.swing handler.

local CORNER_MAP = [==[(
    name: "npc hunter corner",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#...#.#",
                "#...#.#",
                "#.....#",
                "#######",
            ],
            structures: [(5, 1, "player_spawn")],
            mobs: [(2, 1, "stalker_devil")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(CORNER_MAP, 0)
local prey = t.join("assistant")
local start_health = t.health(prey).health
t.run_seconds(10)
local after_health = t.health(prey).health
assert(after_health < start_health, "stalker_devil should hunt by prey_scent and injure prey")
local targeted = t.ledger_rows("targeted")
assert(#targeted > 0, "stalker_devil should acquire a target ledger row")
