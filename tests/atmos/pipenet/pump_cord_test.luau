local conduit_matter = require("@helpers/conduit_matter")
local conduit_channels = require("@helpers/conduit_channels")

local ui_controls = require("@helpers/ui_controls")

-- A pump with no wire under it, and the socket across the room that
-- runs it.
--
-- Atmospherics kit is bolted down where the PLUMBING wants it. A run
-- goes where the departments are, the machines that stand in it go
-- where the run does, and none of that has ever consulted the
-- electrician: requiring a cable under every pump made the grid a
-- hidden second constraint on the pipe layout that no map could see,
-- and the failure it produced was the worst kind -- a machine that
-- looked bolted down and correct and simply never ran.
--
-- So a pipe machine draws the way everything else in a room does
-- (docs/POWER.md, "Outlets and cords"): the wire under its own tile
-- where there is one, and otherwise a cord to the nearest socket
-- passing equipment within `cord_range`. Same BFS as a lamp's, same
-- walls, same closed doors, same ten cells.
--
-- power_ports_test.luau owns what a socket IS and pump_socket_test.luau
-- owns the plumbing fit that shares its name. What is here is only the
-- reach: one pump inside it, one pump past it, and the same map.

-- The room circuit stops at the socket at (3, 2) and there is no cable
-- east of it at all. Two volumetric pumps stand on that bare deck, both
-- mapped running, both plumbed the same way: a charged main behind them
-- and a length of empty pipe in front. The only thing that differs
-- between the two is how far they are from the socket -- ten cells,
-- and twelve.
t.world(
    [==[(
    name: "a pump on a cord",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "################",
                "#G.............#",
                "#a.o...........#",
                "#..............#",
                "#..............#",
                "################",
            ],
            conduits: [
                (x: 11, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 12, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 14, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 11, y: 4, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 12, y: 4, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 14, y: 4, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (13, 1, "player_spawn"),
                (13, 2, "volume_pump", "running", { "dir": "east" }),
                (13, 4, "volume_pump", "running", { "dir": "east" }),
                (1, 2, "apn"),
            ],
        ),
    ],
    roof: [
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
    ],

)]==],
    7
)

local p = t.join()
t.tick()

-- Both mains, as the map commissioned them and before anything has had
-- a chance to move a mole. The boot settles the grid before the first
-- tick, so the far pump has never been fed for an instant.
local charged = assert(conduit_matter.pressure(11, 2))
local far = assert(conduit_matter.pressure(11, 4))
assert(charged > 90.0, "the near main opened the shift commissioned: " .. charged)
assert(far > 90.0, "and so did the far one: " .. far)

assert(conduit_channels.at(13, 2, "power") == "", "there is no wire under the near pump at all")
assert(conduit_channels.at(13, 4, "power") == "", "nor under the far one")
assert(assert(t.structure_at(13, 2)).id == "volume_pump", "the map stood one there")

-- ---------------------------------------------------------------
-- TEN CELLS FROM THE SOCKET: CORDED, AND IT RUNS.
--
-- The panel says `fed` and the gas says the same thing: a volumetric
-- pump has no notion of arriving, so a main whose only outlet is this
-- machine ends EMPTY. Nothing else on this map can move a mole.
-- ---------------------------------------------------------------
t.click(p, 13, 2, assert(t.target_at(p, 13, 2, "volume_pump")))
t.tick()
assert(
    ui_controls.record(ui_controls.live(ui_controls.state(p)).powered).value == true,
    "the socket across the room is behind it"
)
t.ui_close(p)
t.tick()

assert(
    assert(t.structure_at(13, 2)).sprite == "volpump_on_e",
    "and it is drawn running: " .. tostring(assert(t.structure_at(13, 2)).sprite)
)

t.run_seconds(60)
local drained = assert(conduit_matter.pressure(11, 2))
assert(
    drained < charged * 0.05,
    "the corded pump emptied its main into the run in front of it: " .. charged .. " -> " .. drained
)
assert(assert(conduit_matter.pressure(14, 2)) > charged, "which is where it went")

-- ---------------------------------------------------------------
-- TWELVE CELLS FROM IT: PAST THE END OF THE CORD.
--
-- `cord_range` is ten (content/tuning.luau; the engine's own default is
-- one). The far pump is switched on, plumbed identically, and dead
-- -- and it is drawn dead, which is the whole point of the picture rule
-- being `working()` and not `on`.
-- ---------------------------------------------------------------
assert(
    assert(t.structure_at(13, 4)).sprite == "volpump_off_e",
    "and it is drawn dead: " .. tostring(assert(t.structure_at(13, 4)).sprite)
)
assert(
    math.abs(assert(conduit_matter.pressure(11, 4)) - far) < 0.001,
    "sixty seconds and it has moved nothing: " .. far .. " -> " .. assert(conduit_matter.pressure(11, 4))
)
