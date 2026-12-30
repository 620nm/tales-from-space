-- Build a lockbox and exchange one kind of stock part at a time as the recycler runs.
local clock = require("@helpers/clock")
local controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "Vault parts bench",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [(
        rows: ["########", "#......#", "#......#", "#......#", "#......#", "########"],
        structures: [
            (1, 1, "generator"), (1, 2, "generator"),
            (2, 1, "apn", { "mount": "north", "device_link_1": "network_card", "l1_reserve": true }),
            (5, 2, "utility_outlet_port"), (4, 3, "player_spawn"),
            (3, 2, "machine_frame", "wired"), (4, 2, "matter_conveyor"),
        ],
        machines: [(4, 4, "recycler")],
        items: [
            (3, 3, "matter_bin"), (3, 3, "matter_bin"),
            (3, 3, "matter_bin"), (3, 3, "matter_bin"),
            (3, 4, "matter_bin.tier4"), (3, 4, "matter_bin.tier4"),
            (3, 4, "matter_bin.tier4"), (3, 4, "matter_bin.tier4"),
            (3, 4, "machine_board.matter_lockbox"), (4, 3, "part_replacer"),
            (5, 3, "capacitor.tier4"), (5, 3, "servo.tier4"), (5, 3, "micro_laser.tier4"),
            (5, 4, "metal"), (5, 4, "metal"), (5, 4, "metal"),
            (5, 4, "metal"), (5, 4, "metal"), (5, 4, "metal"),
        ],
        conduits: [
            (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: ["........", "........", "........", "........", "........", "........"],
)]==],
    0,
    "free_build"
)

local player = t.join()
t.run_seconds(2.25)
local lift = assert(t.target_at(player, 4, 2, "matter_conveyor"), "conveyor beside the frame")

local function click(x: number, y: number, id: string): ()
    local target = assert(t.target_at(player, x, y, id), "visible " .. id)
    t.click(player, x, y, target)
    t.run_ticks(3)
end

local function take(x: number, y: number, id: string): ()
    click(x, y, id)
    assert(t.hands(player).held == id, "picked up " .. id)
end

local function swap(): ()
    t.swap_hands(player)
    t.tick()
end

local function panel(x: number, id: string): controls.Record
    click(x, 2, id)
    local view = controls.record(controls.state(player, "matter_vault").data)
    assert(view.role == id, "opened " .. id)
    t.ui_close(player, "matter_vault")
    t.tick()
    return view
end

local function fit_bin(): ()
    take(3, 3, "matter_bin")
    click(3, 2, "machine_frame")
    assert(t.hands(player).held == nil, "the frame takes one bin")
end

local function upgrade(x: number, y: number, id: string, count: number, machine: string): ()
    for _ = 1, count do
        take(x, y, id)
        t.use_on_other(player)
        t.run_ticks(2)
        assert(t.hands(player).held == nil, "loaded " .. id .. " into the exchanger")
    end
    swap()
    assert(t.hands(player).held == "part_replacer", "exchanger ready")
    click(if machine == "matter_lockbox" then 3 else 4, 2, machine)
    swap()
end

local function stroke(state: string, seconds: number): SpecRigPlay
    for _ = 1, clock.deadline_ticks(7) do
        local play = t.rig_play(lift)
        if play then
            assert(play.state == state, `expected {state}, saw {tostring(play.state)}`)
            assert(math.abs(play.total_ms - seconds * 1000) < 1, `{state} took {play.total_ms} ms`)
            t.run_ticks(play.end_tick - t.now() + 1)
            return play
        end
        t.tick()
    end
    error("conveyor never started " .. state)
end

local function deposit(pulse: number, belt: number): (number, number)
    take(5, 4, "metal")
    click(4, 4, "recycler")
    assert(t.hands(player).held == nil, "recycler took the stack")
    local arrival = stroke("import_metal", pulse)
    local storage = stroke("store_left_metal", belt)
    assert(arrival.end_tick == storage.start, "the servo starts as the laser finishes")
    return arrival.start, storage.end_tick
end

local function recharge(finish: number, start: number, seconds: number): ()
    local delay = start - finish
    local ticks = clock.deadline_ticks(seconds)
    assert(delay >= ticks and delay <= ticks + 1, `{seconds} s recharge took {delay} ticks`)
end

-- The transfer can spend on the tick after the belt stops. The meter samples
-- between the click and the panel arriving, before the next job can start.
local function charging(finish: number, watts: number): ()
    t.run_seconds(0.5)
    local earliest = t.now() - finish - 1
    local joules = controls.number(panel(4, "matter_conveyor").charge_j)
    local latest = t.now() - finish
    local per_tick = watts / t.tick_hz()
    assert(
        joules >= earliest * per_tick and joules <= latest * per_tick,
        `the {watts} W charger showed {joules} J during refill`
    )
end

take(3, 4, "machine_board.matter_lockbox")
click(3, 2, "machine_frame")
assert(assert(t.structure_at(3, 2)).state == "boarded", "the wired frame accepts the board")
for _ = 1, 3 do
    fit_bin()
end
t.take_from(player, "belt", assert(table.find(t.stored(player, "belt"), "screwdriver")))
t.tick()
assert(t.hands(player).held == "screwdriver", "screwdriver from the engineer's belt")
click(3, 2, "machine_frame")
t.run_seconds(4.25)
assert(assert(t.structure_at(3, 2)).state == "boarded", "three bins cannot finish a lockbox")
swap()
fit_bin()
swap()
click(3, 2, "machine_frame")
t.run_seconds(4.25)
t.store(player, "belt")
t.tick()
assert(assert(t.machine_at(3, 2)).id == "matter_lockbox", "the fourth bin completes the build")
assert(panel(3, "matter_lockbox").capacity == 100, "four stock bins hold 100 sheets")
local stock = panel(4, "matter_conveyor")
assert(stock.connected == true and stock.capacity == 100, "the conveyor sees the new bank")
assert(stock.capacity_j == 60000 and stock.charge_j == 60000, "stock capacitor holds 60 kJ")

-- Change the laser, then the servo. Neither upgrade shortens the recharge.
local _, first = deposit(1.1, 3.8)
charging(first, 10000)
take(4, 3, "part_replacer")
swap()
upgrade(5, 3, "micro_laser.tier4", 1, "matter_conveyor")
local second, second_end = deposit(1.1 / 3, 3.8)
recharge(first, second, 6)
upgrade(5, 3, "servo.tier4", 1, "matter_conveyor")
local third = deposit(1.1 / 3, 3.8 / 3)
recharge(second_end, third, 6)

-- The final ten spaces admit only part of a stack. A full bank lights
-- the red lamp, even with a working network, and the rest waits locally.
deposit(1.1 / 3, 3.8 / 3)
local packed = panel(4, "matter_conveyor")
assert(packed.connected and packed.capacity == 100 and packed.used == 100)
assert(t.target_at(player, 4, 2, "sprite:matter_conveyor_disconnected"), "red lamp at capacity")
click(4, 4, "recycler")
local held = controls.record(controls.state(player, "matter_vault").data)
assert(held.used == 20 and held.queued == 0, "twenty sheets await a free slot")
t.ui_close(player, "matter_vault")
t.tick()

upgrade(3, 4, "matter_bin.tier4", 4, "matter_lockbox")
local expanded = panel(3, "matter_lockbox")
assert(expanded.capacity == 300 and expanded.used == 100, "larger bins preserve a full lockbox")
stroke("import_metal", 1.1 / 3)
stroke("store_left_metal", 3.8 / 3)
assert(panel(3, "matter_lockbox").used == 120, "freeing space pulls in the remaining twenty")
upgrade(5, 3, "capacitor.tier4", 1, "matter_conveyor")
local _, fifth = deposit(1.1 / 3, 3.8 / 3)
charging(fifth, 30000)
local sixth = deposit(1.1 / 3, 3.8 / 3)
recharge(fifth, sixth, 2)
t.run_seconds(2.25)
local full = panel(4, "matter_conveyor")
assert(full.capacity_j == 60000 and full.charge_j == 60000, "the faster charger still holds 60 kJ")
assert(full.capacity == 300 and full.left == 180, "all six stacks fit beyond the stock limit")
assert(#t.script_errors() == 0, "no script errors during assembly or exchange")
