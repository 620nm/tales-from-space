local ui_controls = require("@helpers/ui_controls")

-- A running gas turbine outlives the body that threw its switch: each
-- section's turns are a task that body's chain started (the engine's
-- docs/luau-api/runtime.md), and a gibbed body is no transfer, so the rotor
-- keeps checking in and the heat behind its compressor keeps wearing it
-- (turbine.dm:634-640); a second player's window shows it. Turns canceled
-- outright (a transfer off the map, a quarantine) leave a stalled run that
-- reads stopped, its watts' lease lapsing unrenewed; the switch restarts it,
-- and a start it refuses (here, a line missing its outlet) halts it instead.

local CHANNEL = "turbine"

-- The generator feeds the APC, whose socket at (6, 4) cords the console
-- and whose hub the console and rotor are joined to; the main runs on
-- under the rotor at (3, 1), the bus its watts feed.
-- The intake pocket at (1, 1) is far hotter than tier-one parts are rated
-- for (50000 K, turbine_parts.dm:43-47) and dense enough to stay so: the
-- tile's own floor and walls soak heat (a light 60000 K pocket read 30000 K
-- by the first pass), so it sits on reinforced floor inside reinforced
-- walls, the pack's least-radiant (`content/compositions.luau`), and the
-- sections stop air (turbine.dm:10). The tile ahead of the outlet, (5, 1),
-- starts as wall, sealing off an empty exhaust chamber at (6..7, 1). The
-- player stands in the air beside the rotor and the console.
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
                (1, 4, "apc", { "device_link_1": "network_card" }),
                (2, 1, "inlet_compressor", "closed", { "dir": "east" }),
                (3, 1, "core_rotor", "closed", { "dir": "east" }),
                (4, 1, "turbine_outlet", "closed", { "dir": "east" }),
            ],
            machines: [(4, 3, "turbine_computer")],
            links: [(1, 4, 3, 1), (1, 4, 4, 3)],
            painted: [
                (1, 1, "hot_nitrogen"),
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
        "hot_nitrogen": (rows: [("n2", 1000.0)], temperature_k: 300000.0, amount: per_m3),
        "room_air": (rows: [("n2", 32.9), ("o2", 8.7)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    0
)

local p = t.join()
t.tick()

-- What `player`'s console window shows.
local function reading(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "the console's window is open"))
    return ui_controls.record(panel.data)
end

local function integrity(player: number): number
    return ui_controls.number(reading(player).integrity)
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

local function click(player: number, x: number, y: number, id: string, seconds: number): ()
    t.click(player, x, y, assert(t.target_at(player, x, y, id)))
    t.run_seconds(seconds)
end

-- Presses one control in `player`'s open window, by its current address.
local function press(player: number, suffix: string): ()
    local address = assert(t.ui_document(player, CHANNEL), "the window has an address")
    t.ui_press(player, "doc/" .. address.document .. "/" .. address.generation .. suffix)
end

-- Open the auto-linked console and throw the switch once the rotor answers.
click(p, 4, 3, "turbine_computer", 0.2)
assert(reading(p).linked == true, "the console auto-links the hub's turbine at round start")
assert(
    eventually(function()
        return reading(p).connected == true
    end, 5),
    "the linked rotor answers over the network"
)
press(p, "/toggle_power")
assert(
    eventually(function()
        return reading(p).active == true
    end, 5),
    "the switch starts a linked turbine"
)

-- One pass of wear, then the body goes.
local intake_k = ui_controls.number(reading(p).intake_k)
local rating_k = ui_controls.number(reading(p).max_temperature_k)
local under = string.format("the intake reads %.0f K, under %.0f K", intake_k, rating_k)
assert(intake_k > rating_k, under)
assert(eventually(function()
    return integrity(p) < 100
end, 5), "heat past the rating wears the rotor")
local before = integrity(p)
assert(
    t.staff_action(p, "lunatic/tfs:body_gib", { target = t.body_id(p) }).ok,
    "the body that threw the switch is gone"
)

-- A second player opens the console: the run still turns, still wearing.
local q = t.join()
t.run_ticks(2)
assert(t.hands(q).held == nil, "an empty hand opens the console")
click(q, 4, 3, "turbine_computer", 0.2)
assert(
    eventually(function()
        return reading(q).active == true
    end, 5),
    "the run outlives its starter"
)
assert(eventually(function()
    return integrity(q) < before - 0.3
end, 8), "and its rotor still takes its turns")

-- The rotor's last watts on the record: rows are written only on a change,
-- whether a turn set them or their lease lapsed.
local function watts(): number?
    local last: number? = nil
    for _, row in ipairs(t.ledger_rows("source_output_set")) do
        local pos = row.pos
        if pos ~= nil and pos[1] == 3 and pos[2] == 1 then
            last = ui_controls.number(row.watts)
        end
    end
    return last
end

-- Open the exhaust: the shaft spins and the rotor feeds the grid.
assert(t.set_composition(5, 1, "plating"), "the exhaust opens")
assert(eventually(function()
    return ui_controls.number(reading(q).rpm) > 0
end, 6), "hot gas through the stages spins the shaft")
assert((watts() or 0) > 0, "the spinning rotor feeds the grid")

-- Each section's turns canceled outright, as a quarantine or a transfer
-- off the map does (the engine's docs/luau-api/runtime.md). The watts were
-- last leased at most one 2 s pass before, for three passes
-- (lib/power/gas_turbine_turns.luau): they hold for 4 s and are gone by 6.
local function stall(): ()
    local held = assert(watts(), "the rotor has set its watts")
    assert(held > 0, "and is feeding the grid")
    local canceled = 0
    for x = 2, 4 do
        canceled += t.cancel_tasks(assert(t.structure_at(x, 1)).entity)
    end
    assert(canceled >= 3, "the three sections' turns are canceled: " .. canceled)
    t.run_seconds(3.6)
    assert(watts() == held, "the lease holds the watts a pass or two")
    assert(eventually(function()
        return watts() == 0
    end, 3), "then lapses, taking the watts off with no turn to do it")
end
stall()
-- The window's own refresh is the console's, untouched by the cancel.
assert(eventually(function()
    return reading(q).active == false
end, 4), "a rotor two passes silent reads stopped")

-- Presses the switch in `player`'s open window; answers what it heard.
local function toggle(player: number): { string }
    local _ = t.messages(player)
    press(player, "/toggle_power")
    t.run_seconds(0.6)
    return t.messages(player)
end

-- The switch restarts it: each section shut, then turning again in a new run.
toggle(q)
assert(
    eventually(function()
        return reading(q).active == true
    end, 5),
    "the switch restarts the run"
)
assert(assert(t.structure_at(3, 1)).state == "running", "the rotor turns again")
-- Read off the window's own refresh, never reopened.
assert(eventually(function()
    return ui_controls.number(reading(q).rpm) > 0
end, 8), "and its sections take their turns afresh, the window redrawing them")
assert(eventually(function()
    return (watts() or 0) > 0
end, 4), "feeding the grid again")

-- Stall it again, then take the outlet away: the line is no longer whole,
-- so the switch's start is refused and the stalled run it refuses is halted.
stall()
local outlet = assert(t.structure_at(4, 1), "the outlet stands")
assert(t.destroy(outlet.entity) == nil, "the outlet is removed")
assert(t.structure_at(4, 1) == nil, "and is gone from its tile")
local heard = toggle(q)
assert(
    table.find(heard, "The turbine's line is not linked. Check the line at the rotor first.") ~= nil,
    "the start is refused: " .. table.concat(heard, " | ")
)
-- The rotor no longer stands on the hub as a working turbine, so the
-- window claims none of its readings; the run it refused is halted. If the
-- blowout from removing the outlet pushed `q` out of reach, step back and reopen.
if t.ui(q, CHANNEL) == nil then
    local qx = t.pos(q)
    if qx < 3 then
        t.move(q, "east")
        t.run_ticks(2)
    end
    click(q, 4, 3, "turbine_computer", 0.2)
end
assert(reading(q).active ~= true and reading(q).connected == false, "the stalled run is stopped")
for sx = 2, 3 do
    local section = assert(t.structure_at(sx, 1))
    assert(section.state == "closed", "and every section left shut: " .. tostring(section.state))
end
assert(watts() == 0, "with its watts still off")
