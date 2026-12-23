local ui_controls = require("@helpers/ui_controls")

-- A steam turbine mapped running (the core rotor's `running` placement knob):
-- the line links as it stands up and its first run starts with no hand on a
-- console, while the same line mapped without the knob stays shut. The
-- running line keeps turning past its first passes, so the start was a
-- real run, not a state painted on at boot. Losing any one section of a
-- running line shuts the two left standing and ends the core's watts.
t.world(
    [==[(
    name: "turbine hall",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "reinforced_wall")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
    },
    levels: [
        (
            rows: [
                "############",
                "#r.........#",
                "############",
                "#..........#",
                "############",
                "#r.........#",
                "############",
                "#r.........#",
                "############",
            ],
            conduits: [
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 5, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 7, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (7, 3, "player_spawn"),
                (2, 1, "steam_inlet", "closed", { "dir": "east" }),
                (3, 1, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 1, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 3, "steam_inlet", "closed", { "dir": "east" }),
                (3, 3, "steam_core", "closed", { "dir": "east" }),
                (4, 3, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 5, "steam_inlet", "closed", { "dir": "east" }),
                (3, 5, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 5, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 7, "steam_inlet", "closed", { "dir": "east" }),
                (3, 7, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 7, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            painted: [
                (1, 1, "hot_steam"), (1, 5, "hot_steam"), (1, 7, "hot_steam"),
                (1, 3, "room_air"),
                (5, 3, "room_air"),
                (6, 3, "room_air"),
                (7, 3, "room_air"),
                (8, 3, "room_air"),
                (9, 3, "room_air"),
                (10, 3, "room_air"),
            ],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
        "............",
        "............",
        "............",
        "............",
        "............",
    ],
    blends: {
        "room_air": (rows: [("n2", 32.9), ("o2", 8.7)], temperature_k: 293.15, amount: per_m3),
        "hot_steam": (rows: [("water", 1000.0)], temperature_k: 700.0, amount: per_m3),
    },
)]==],
    0
)

local _ = t.join()
t.tick()

local function state_at(x: number, y: number): string?
    return assert(t.structure_at(x, y), "a section stands at " .. x .. "," .. y).state
end

local function line_in(y: number, state: string): boolean
    return state_at(2, y) == state and state_at(3, y) == state and state_at(4, y) == state
end

local function eventually(holds: () -> boolean, seconds: number): boolean
    local waited = 0
    while not holds() do
        if waited >= seconds then
            return false
        end
        t.run_seconds(0.2)
        waited += 0.2
    end
    return true
end

-- The last `source_output_set` row of the core in row `y`.
local function last_output(y: number): { [string]: any }?
    local last: { [string]: any }? = nil
    for _, row in t.ledger_rows("source_output_set") do
        local at = row.pos
        if at ~= nil and at[1] == 3 and at[2] == y then
            last = row :: any
        end
    end
    return last
end

local function watts(y: number): number
    local row = last_output(y)
    return if row ~= nil then ui_controls.number(row.watts) else 0
end

t.run_seconds(0.5)
assert(line_in(1, "running"), "the line mapped running turns from the start")
assert(line_in(3, "closed"), "the line mapped without the knob stays shut")

-- Past a few passes (one every 2 s), the run is still turning: its core's
-- checks found the line whole rather than halting it.
t.run_seconds(6)
assert(line_in(1, "running"), "the mapped run keeps turning past its first passes")
assert(line_in(3, "closed"), "the unmapped line never started")

-- A live core removed orphans both ends; each shuts itself.
assert(t.destroy(assert(t.structure_at(3, 1)).entity) == nil, "the live core is removed")
assert(eventually(function()
    return state_at(2, 1) == "closed" and state_at(4, 1) == "closed"
end, 3), "both orphaned ends close")

-- Either end removed shuts the two sections left and ends the core's lease.
local ENDS: { { y: number, gone: number, left: number } } = {
    { y = 5, gone = 2, left = 4 },
    { y = 7, gone = 4, left = 2 },
}
for _, case in ENDS do
    local core = assert(t.structure_at(3, case.y)).entity
    assert(eventually(function()
        return watts(case.y) > 0 and (t.bus_supply(core) or 0) > 0
    end, 12), "row " .. case.y .. " feeds its cable")
    assert(t.destroy(assert(t.structure_at(case.gone, case.y)).entity) == nil, "an end is removed")
    assert(eventually(function()
        return state_at(3, case.y) == "closed" and state_at(case.left, case.y) == "closed"
    end, 5), "row " .. case.y .. ": the two sections left close")
    assert(eventually(function()
        return (t.bus_supply(core) or 0) == 0
    end, 3), "row " .. case.y .. ": the grid loses the watts")
    local last = assert(last_output(case.y))
    assert(ui_controls.number(last.watts) == 0, "the core feeds zero watts")
    assert(last.hold_s == nil, "and its lease is gone")
end
assert(#t.script_errors() == 0, "no handler threw")
