-- Ownership is physical, including the contested midpoint between two lifts.
local vault = require("@helpers/vault")

t.world(
    [==[(
    name: "Shared lockbox row",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [(
        rows: ["#########", "#.......#", "#.......#", "#.......#", "#.......#", "#########"],
        structures: [
            (3, 3, "player_spawn", { "fallback": true }),
            (1, 1, "generator"), (2, 1, "apn", { "mount": "north", "device_link_1": "network_card" }),
            (4, 1, "utility_outlet_port"), (2, 2, "matter_conveyor"), (6, 2, "matter_conveyor"),
        ],
        machines: [(3, 2, "matter_lockbox"), (4, 2, "matter_lockbox"), (5, 2, "matter_lockbox")],
        conduits: [
            (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [".........", ".........", ".........", ".........", ".........", "........."],
)]==],
    0,
    "free_build"
)

local builder = t.join()
t.run_seconds(3)

local function inspect(x: number, capacity: number): ()
    local view = vault.open(builder, x, 2, "matter_conveyor")
    assert(view.connected and view.powered, "both conveyors use the same outlet")
    assert(view.capacity == capacity, `expected {capacity} slots at {x}, saw {tostring(view.capacity)}`)
    vault.close(builder)
end

local function work(tool: string): ()
    t.take_from(builder, "belt", assert(table.find(t.stored(builder, "belt"), tool)))
    t.tick()
    vault.click(builder, 3, 2, "matter_lockbox")
    t.store(builder, "belt")
    t.run_seconds(1.5)
end

local function cross(direction: "east" | "west"): ()
    for _ = 1, 2 do
        t.move(builder, direction)
        t.run_seconds(0.3)
    end
end

inspect(2, 200)
cross("east")
inspect(6, 100)
cross("west")
work("screwdriver")
inspect(2, 100)
local mid = assert(t.target_at(builder, 4, 2, "matter_lockbox"))
assert(table.find(t.overlays(mid), "matter_lockbox_middle"), "an open panel keeps its neighbor")
work("crowbar")
inspect(2, 0)
assert(assert(t.structure_at(2, 2)).state == "disconnected", "the break isolates the west lift")
assert(table.find(t.overlays(mid), "matter_lockbox_end_left"), "the remaining tower caps the new end")
cross("east")
inspect(6, 200)
assert(#t.script_errors() == 0, "the east lift now owns the midpoint")
