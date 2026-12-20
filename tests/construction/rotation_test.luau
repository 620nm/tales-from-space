local conduit_matter = require("@helpers/conduit_matter")
local conduit_channels = require("@helpers/conduit_channels")

-- Loose atmos fittings rotate in place: Alt+right is clockwise and
-- Alt+left counter-clockwise (lib/turning.luau); this spec enters the
-- same server commands directly and proves the direction survives the
-- fitting-to-machine construction round trip.
t.world(
    [==[(
    name: "rotation",
    legend: { '.': (composition: (components: [(component: "station_base")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [(1, 2, "player_spawn")],
            items: [
                (1, 2, "wrench"),
                (2, 2, "connector_port_fitting"),
            ],
            // North is the engine's old automatic choice. West is also valid,
            // so a player-selected west can be distinguished from that fallback.
            conduits: [
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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

local p = t.join()
t.tick()
local fitting = t.target_at(p, 2, 2, "connector_port_fitting")
assert(fitting ~= nil, "the streamed loose fitting is targetable")

-- Alt+right turns clockwise: three turns reach east.
for _ = 1, 3 do
    t.use_item(p, fitting, "alt_secondary")
end
t.use_item(p, fitting, "alt_secondary")
t.use_item(p, fitting, "alt_secondary")
assert(#t.ledger_rows("Rotated") == 5, "every accepted quarter-turn is recorded")

t.click(p, 1, 2, assert(t.target_at(p, 1, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(p).held == "wrench", "the wrench is in hand")
t.click(p, 2, 2, fitting)
t.run_seconds(2.5)

local port = t.structure_at(2, 2)
assert(port ~= nil and port.id == "connector_port", "the fitting became a port")
assert(assert(port).sprite == "connector_port_w", "the chosen west facing survived anchoring")
assert(t.target_at(p, 2, 2, "connector_port_fitting") == nil, "the loose fitting was consumed")

-- Taking it back up returns the component item rather than deleting it,
-- and that item remembers the direction when it is fastened again.
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "connector_port")))
t.run_seconds(2.5)
local returned = t.target_at(p, 2, 2, "connector_port_fitting")
assert(returned ~= nil, "unwrenching returned the fitting item")
t.click(p, 2, 2, returned)
t.run_seconds(2.5)
port = t.structure_at(2, 2)
assert(port ~= nil and port.sprite == "connector_port_w", "the returned fitting kept west")

-- Anchoring is the boundary: the standing port declares no turn gesture,
-- so the same claim cannot turn live conduit topology behind the server's back.
local anchored = t.target_at(p, 2, 2, "connector_port")
local offered, why = pcall(t.use_item, p, assert(anchored), "alt_secondary")
assert(
    not offered and string.find(tostring(why), "does not offer that gesture", 1, true) ~= nil,
    "a standing port offers no turn: " .. tostring(why)
)
t.tick()
port = t.structure_at(2, 2)
assert(assert(port).sprite == "connector_port_w", "an anchored fixture refuses rotation")
assert(#t.ledger_rows("Rotated") == 5, "a refused turn creates no ledger row")

-- A connector carries a Stub, but ordinary binary and trinary devices
-- do not. Their loose fitting's Facing must survive the same boundary:
-- it decides both the anchored sprite and which mouths join the grid.
t.world(
    [==[(
    name: "rotated device topology",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            items: [(4, 3, "wrench"), (3, 2, "manual_valve_fitting")],
            // Both axes are completely plumbed. Automatic alignment therefore
            // chooses north first; an explicit east is the only reason this
            // valve may join the west/east pair instead.
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [(4, 3, "player_spawn"), (1, 2, "passive_vent")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

local q = t.join()
t.tick()
local valve_fitting = t.target_at(q, 3, 2, "manual_valve_fitting")
assert(valve_fitting ~= nil, "the valve fitting is targetable")
for _ = 1, 3 do
    t.use_item(q, valve_fitting, "alt_secondary")
end -- south -> east

t.click(q, 4, 3, assert(t.target_at(q, 4, 3, "wrench")))
t.run_ticks(2)
t.click(q, 3, 2, valve_fitting)
t.run_seconds(2.5)

local valve = t.structure_at(3, 2)
assert(valve ~= nil and valve.id == "manual_valve", "the rotated valve was fastened")
assert(valve.sprite == "valve_shut_ew", "a non-stub device keeps the fitting's facing")
assert(conduit_channels.at(3, 2, "pipe") == "", "the valve replaces its center length")

-- Open it, then vent the room. The passive vent is attached to the
-- west run. East drains only if the valve's actual topology is EW;
-- north remains charged only if it did not silently fall back to NS.
t.drop(q)
t.run_ticks(2)
t.click(q, 3, 2, assert(t.target_at(q, 3, 2, "manual_valve")))
t.run_seconds(2)
assert(assert(t.structure_at(3, 2)).state == "open", "the valve opened")
assert(t.set_composition(5, 1, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(80)
assert(t.is_breached(5, 1), "the room opened to space")
assert(
    assert(conduit_matter.pressure(4, 2)) < 25.0,
    "the selected east mouth joined the vented west run: " .. assert(conduit_matter.pressure(4, 2))
)
assert(
    assert(conduit_matter.pressure(3, 1)) > 90.0,
    "the unselected north run stayed sealed: " .. assert(conduit_matter.pressure(3, 1))
)
