local ui_controls = require("@helpers/ui_controls")

-- Running a steam turbine from its console (turbine_computer.dm:85-119): the
-- switch starts a linked line and the three sections turn; steam spins the
-- shaft and feeds the grid once the exhaust can empty; the switch will not
-- stop it above 1000 rpm (turbine_computer.dm:94), and a running section's
-- panel stays shut (turbine.dm:169-171). Heat past the rating wearing the
-- rotor is turbine_look_test.luau's.

local CHANNEL = "turbine"

-- The generator feeds the APN, whose socket at (6, 4) cords the console
-- and whose hub the console and rotor are joined to; the main runs on
-- under the rotor at (3, 1), the bus its watts feed.
-- The intake pocket at (1, 1) is hot dense steam, on reinforced floor inside
-- reinforced walls, which soak the least heat (`content/compositions.luau`).
-- The tile ahead of the exhaust, (5, 1), starts as wall, sealing off an empty
-- chamber at (6..7, 1). The player stands in the air beside the console.
t.world(
    [==[(
    name: "turbine hall",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'R': (composition: (components: [(component: "station_base"), (component: "reinforced_wall")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#R#######",
                "Rr...#..#",
                "#R...####",
                "#G......#",
                "#a....o.#",
                "#########",
            ],
            conduits: [
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (3, 2, "player_spawn"),
                (1, 4, "apn", { "device_link_1": "network_card" }),
                (2, 1, "steam_inlet", "closed", { "dir": "east" }),
                (3, 1, "steam_core", "closed", { "dir": "east" }),
                (4, 1, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            machines: [(4, 3, "turbine_computer")],
            links: [(1, 4, 3, 1), (1, 4, 4, 3)],
            items: [(2, 2, "screwdriver")],
            painted: [
                (1, 1, "hot_steam"),
                (2, 2, "room_air"), (3, 2, "room_air"), (4, 2, "room_air"), (1, 3, "room_air"),
                (2, 3, "room_air"), (3, 3, "room_air"), (4, 3, "room_air"), (5, 3, "room_air"),
                (6, 3, "room_air"), (7, 3, "room_air"), (1, 4, "room_air"), (2, 4, "room_air"),
                (3, 4, "room_air"), (4, 4, "room_air"), (5, 4, "room_air"), (6, 4, "room_air"),
                (7, 4, "room_air"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
    blends: {
        "hot_steam": (rows: [("water", 1000.0)], temperature_k: 700.0, amount: per_m3),
        "room_air": (rows: [("n2", 32.9), ("o2", 8.7)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    0
)

local p = t.join()
t.tick()

local SECTIONS = { { 2, 1 }, { 3, 1 }, { 4, 1 } }

-- The console window's readout, as the player sees it.
local function reading(): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(p, CHANNEL), "the console's window is open"))
    return ui_controls.record(panel.data)
end

local function number(field: string): number
    return ui_controls.number(reading()[field])
end

-- Runs until `holds` answers true, at most `seconds`: the window redraws
-- every 2 s, so a pass shows up to a refresh late.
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

local function all_in(state: string): boolean
    for _, at in ipairs(SECTIONS) do
        if assert(t.structure_at(at[1], at[2])).state ~= state then
            return false
        end
    end
    return true
end

local function click(x: number, y: number, id: string, seconds: number): { string }
    local _ = t.messages(p)
    t.click(p, x, y, assert(t.target_at(p, x, y, id)))
    t.run_seconds(seconds)
    return t.messages(p)
end

local function control(suffix: string): string
    local address = assert(t.ui_document(p, CHANNEL), "the window has an address")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function press_power(): { string }
    local _ = t.messages(p)
    t.ui_press(p, control("/toggle_power"))
    t.run_seconds(0.6)
    return t.messages(p)
end

-- Open the auto-linked console and wait for the hub's turbine to answer.
click(4, 3, "turbine_computer", 0.2)
assert(reading().linked == true, "the console auto-links the hub's turbine at round start")
assert(
    eventually(function()
        local window = assert(t.ui_document(p, CHANNEL), "the window has an address")
        return ui_controls.find(p, "/toggle_power", window) ~= nil
    end, 30),
    "the switch is drawn once the rotor answers"
)
-- The free hand takes the screwdriver now. Loose things on a floor drift with
-- its air, so look for it rather than trust where the map laid it.
local function find_item(id: string): (number, number)
    for x = 1, 7 do
        for y = 1, 4 do
            for _, item in ipairs(t.items_at(x, y)) do
                if item == id then
                    return x, y
                end
            end
        end
    end
    error("no " .. id .. " on the floor")
end
local sx, sy = find_item("screwdriver")
click(sx, sy, "screwdriver", 0.2)
assert(t.hands(p).held == "screwdriver", "the screwdriver is in hand")
press_power()
assert(
    eventually(function()
        return reading().active == true
    end, 30),
    "the switch starts a linked turbine"
)
assert(all_in("running"), "every section turns")
t.run_seconds(5)
assert(reading().active == true, "a healthy multi-chunk pass stays active past two pass periods")

-- A pass with the exhaust walled: nothing leaves, so nothing turns the shaft
-- (turbine.dm:673-676).
assert(number("rpm") == 0 and number("power_w") == 0, "no exhaust is no rpm and no power")

-- What the main under the rotor carries while the rotor feeds nothing: the
-- generator's own watts.
local rotor = assert(t.structure_at(3, 1)).entity
local idle_supply = assert(t.bus_supply(rotor), "the rotor stands on the main")

-- Open the tile ahead of the outlet onto the empty chamber: the next pass
-- ejects and spins the shaft past the switch's 1000 rpm.
assert(t.set_composition(5, 1, "plating"), "the exhaust opens")
assert(eventually(function()
    return number("rpm") > 1000
end, 36), "steam through the stages spins the shaft past 1000 rpm")
assert(number("power_w") > 0, "and makes watts")
-- The rotor's watts, leased (docs/power/steam-turbine.md), reach the main.
local set = t.ledger_rows("source_output_set")
local last = assert(set[#set], "the rotor's watts are on the record")
local at = last.pos
assert(at ~= nil and at[1] == 3 and at[2] == 1, "set on the rotor")
assert(ui_controls.number(last.watts) > 0, "to the watts it makes")
assert(ui_controls.number(last.hold_s) > 0, "on a lease")
assert(eventually(function()
    return math.abs((t.bus_supply(rotor) or 0) - idle_supply - number("power_w")) < 1
end, 36), "the main carries the rotor's watts on top of the generator's")

-- The switch will not stop a shaft this fast.
local refused = press_power()
assert(
    table.find(refused, "The rotor is spinning too fast to stop safely. Let it slow down first.")
        ~= nil,
    "the stop is refused above 1000 rpm"
)
assert(reading().active == true, "and the turbine runs on")

-- A running section's panel stays shut.
local refusal = "Stop the turbine before you open its panel."
assert(table.find(click(4, 1, "steam_exhaust", 0.2), refusal) ~= nil, "the panel is refused")
assert(assert(t.structure_at(4, 1)).state == "running", "and the outlet keeps turning")
t.run_seconds(5)
assert(reading().active == true, "the following long pass is still healthy")
assert(
    math.abs((t.bus_supply(rotor) or 0) - idle_supply - number("power_w")) < 1,
    "and its output lease stays renewed"
)

-- The valve throttles the intake to its floor.
local valve = control("/regulate")
t.ui_edit(p, valve, "0.01")
t.ui_press(p, valve, "change")
assert(
    eventually(function()
        return math.abs(number("intake") - 0.01) < 1e-9
    end, 30),
    "the valve throttles the intake"
)

-- Wall the exhaust again: nothing leaves, so the next pass turns nothing
-- (turbine.dm:673-676) and the shaft reads under 1000 rpm.
assert(t.set_composition(5, 1, "wall"), "the exhaust shuts")
assert(eventually(function()
    return number("rpm") <= 1000
end, 36), "a shaft with no exhaust stops turning")

-- Now the switch stops it, and the panel opens.
press_power()
assert(
    eventually(function()
        return reading().active == false
    end, 30),
    "the switch stops it"
)
assert(all_in("closed"), "every section stands still")
click(4, 1, "steam_exhaust", 0.2)
assert(assert(t.structure_at(4, 1)).state == "open", "a stopped section's panel opens")
