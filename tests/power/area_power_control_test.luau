-- A room behind a power-only box. It has no network card and so no network:
-- it feeds the room all the same, turns the room's lights down when it falls
-- back on its battery, sheds by the same ladder and raises the same alarm
-- (content/lib/power/area_power_panel.luau). What such a room does without is
-- the hub: nothing is joined, and an air alarm there tells nobody.
t.world(
    [==[(
    name: "power-only room",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
        'l': (composition: (components: [(component: "station_base")]), fixture: Some(Light)),
    },
    levels: [
        (
            rows: [
                "########",
                "#G....o#",
                "#....l.#",
                "########",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (4, 1, "apc", { "l1_reserve": true }),
                (5, 1, "air_alarm", { "device_link_1": "network_card" }),
            ],
            items: [(3, 2, "wirecutters"), (3, 2, "cable_coil")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    0
)

local ALARM = "lunatic/tfs:power_alarm"
local AMBER = "#C87A28"

local p = t.join()
t.tick()
t.run_seconds(5)

local function box(): SpecStructureAt
    return assert(t.structure_at(4, 1))
end
local function lamp(): SpecLight
    return assert(t.light_at(5, 2))
end

assert(assert(t.outlet_at(6, 1)).channels["l1"] == "nominal", "the room's port is live")
assert(lamp().emits and lamp().power == 1.0, "and its light burns full")
assert(#t.ledger_rows("link_accepted") == 0, "nothing in the room is joined to anything")

-- The mains go: the room runs on the battery with its lights turned down.
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "wirecutters")))
t.run_ticks(2)
t.click_conduit(p, 3, 1, assert(t.conduit_instance(3, 1, "power", "l2")))
t.run_seconds(6)
assert(assert(t.store_at(4, 1)).on_reserve, "the box is on its battery")
assert(lamp().emits and math.abs(lamp().power - 0.45) < 1e-6, "the light is turned down: " .. lamp().power)
assert(box().fields[ALARM] == nil, "a full battery is no alarm")

-- The ladder: lights go under 15%, and the alarm is up.
t.set_store_charge(4, 1, 0.1)
t.run_seconds(5)
assert(assert(assert(t.store_at(4, 1)).gates).lighting == false, "lighting is shed")
assert(lamp().color == AMBER, "the light falls back on its own cell: " .. lamp().color)
assert(box().fields[ALARM] == true, "and the alarm is raised")

-- The mains come back: the ladder unwinds and the lights with it.
t.drop(p)
t.run_ticks(2)
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "cable_coil")))
t.run_ticks(2)
t.click_tile(p, 3, 1)
t.run_seconds(2)
t.set_store_charge(4, 1, 0.9)
t.run_seconds(6)
assert(lamp().emits and lamp().power == 1.0, "the light is back up: " .. lamp().power)
assert(box().fields[ALARM] == nil, "and the alarm is down")
