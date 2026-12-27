-- A dark shaft with a solid north wall and a shut east door. The floor
-- northeast of the head is hidden even on the exact diagonal.
local controls = require("@helpers/ui_controls")

t.world([==[(
    name: "intake echoes",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    blends: { "pool": (rows: [("tholin_slurry", 7200)], temperature_k: 200.0, amount: total) },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (substrate: Open)),
    },
    levels: [
        (rows: ["#######", "#######", "#######", "##.####", "#######", "#######", "#######"], painted: [(2, 3, "pool")]),
        (
            rows: ["#######", "#.....#", "#..#..#", "#.o...#", "#.....#", "#.....#", "#######"],
            painted: [(1, 3, "pool"), (2, 3, "pool"), (3, 3, "pool"), (3, 4, "pool")],
            structures: [(4, 3, "airlock")],
        ),
        (rows: ["#######", "#.....#", "#.....#", "#..o..#", "#.....#", "#.....#", "#######"]),
        (
            rows: ["#######", "#.....#", "#.....#", "#.....#", "#.....#", "#.....#", "#######"],
            structures: [(3, 3, "intake"), (4, 3, "player_spawn", {"fallback": true})],
        ),
    ],
    roof: [".......", ".......", ".......", ".......", ".......", ".......", "......."],
)]==], 0)
local p = t.join()
t.run_seconds(1)
t.click(p, 3, 3, assert(t.target_at(p, 3, 3, "intake")))
t.run_seconds(0.6)
controls.press(p, "/act/bottom", nil, assert(t.ui_document(p, "intake")))
t.run_seconds(3.2)
local panel = controls.record(controls.state(p, "intake").data)
assert(panel.level == 1 and panel.travel == "idle")
local echo = controls.text(panel.sonar)
assert(echo:sub(56, 66) == "??#.~.#????", "the door hides the east passage")
assert(echo:sub(50, 51) == "#?", "the beam cannot slip through a sealed corner")
assert(echo:sub(39, 39) == "?" and echo:sub(72, 72) == ".", "only the south floor returns")
