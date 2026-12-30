-- A local stack survives a broken recycler or a mid-trip power cut exactly once.
local power_window = require("@helpers/power_window")
local controls = require("@helpers/ui_controls")

local CHANNEL = "matter_vault"
local BENCH = [==[(
    name: "Recycler recovery",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [(
        rows: ["#######", "#.....#", "#.....#", "#.....#", "#.....#", "#######"],
        structures: [
            (3, 2, "player_spawn"), (3, 1, "matter_conveyor"),
            (5, 1, "generator"), (4, 1, %s), (4, 2, "utility_outlet_port"),
        ],
        machines: [(2, 1, "matter_lockbox"), (4, 3, "recycler")],
        items: [(2, 2, "metal"), (2, 3, "wrench"), %s],
        conduits: [
            (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [".......", ".......", ".......", ".......", ".......", "......."],
)]==]

local function bench(networked: boolean, items: string?): number
    local supply = if networked
        then '"apn", { "mount": "north", "device_link_1": "network_card" }'
        else '"apc", { "mount": "north" }'
    t.world(string.format(BENCH, supply, items or '(3, 3, "frag_grenade")'), 0)
    local player = t.join("assistant")
    t.run_seconds(3)
    return player
end

local function click(player: number, x: number, y: number, id: string): ()
    local target = assert(t.target_at(player, x, y, id), id .. " visible")
    t.click(player, x, y, target)
    t.run_ticks(3)
end

local function view(player: number): controls.Record
    for _, fault in t.script_errors() do
        error(fault.file .. " " .. fault.why)
    end
    local document = controls.record(assert(t.ui(player, CHANNEL), "stock panel open"))
    return controls.record(document.data)
end

local function close(player: number): ()
    t.ui_close(player)
    t.tick()
end

local function load_recycler(player: number): ()
    local stack = assert(t.target_at(player, 2, 2, "metal"))
    assert(t.stack_count(stack) == 30, "one full input stack")
    t.click(player, 2, 2, stack)
    t.run_ticks(3)
    assert(t.hands(player).held == "metal", "picked up the sheets")
    click(player, 4, 3, "recycler")
    assert(t.hands(player).held == nil and t.count_items("metal") == 0, "all sheets taken in")
end

local function wait_for_belt(lift: SpecObservedTarget): ()
    for _ = 1, 8 * t.tick_hz() do
        local play = t.rig_play(lift)
        if play and play.state == "store_left_metal" then
            return
        end
        t.tick()
    end
    error("the conveyor never started moving the metal to the west tower")
end

local function recovered(player: number): ()
    assert(t.count_items("metal") == 1, "exactly one loose stack in the room")
    local stack = assert(t.target_at(player, 4, 3, "metal"), "stack on the recycler tile")
    assert(t.stack_count(stack) == 30, "all thirty sheets recovered")
end

-- The APC supplies power alone. A full local stack is still in the recycler
-- when the grenade goes off beside it, two tiles south of the conveyor.
local solo = bench(false)
click(solo, 3, 1, "matter_conveyor")
local isolated = view(solo)
assert(isolated.powered == true and isolated.connected == false, "power without a network")
assert(t.target_at(solo, 3, 1, "sprite:matter_conveyor_disconnected"), "red conveyor lamp")
close(solo)
load_recycler(solo)
click(solo, 4, 3, "recycler")
assert(view(solo).used == 30, "the isolated recycler holds the whole stack")
close(solo)
click(solo, 3, 3, "frag_grenade")
t.use_self(solo)
t.tick()
t.throw(solo, 3, 3)
t.run_seconds(0.5)
assert(assert(t.item_at(3, 3, "frag_grenade")).state == "armed", "live grenade beside recycler")
for _ = 1, 2 do
    t.move(solo, "west")
    t.run_seconds(0.3)
end
t.run_seconds(5)
assert(t.machine_at(4, 3) == nil, "the blast destroyed the recycler")
assert(assert(t.structure_at(3, 1)).id == "matter_conveyor", "the conveyor is beyond the blast")
recovered(solo)
assert(#t.script_errors() == 0, "clean blast and spill")

-- On the APN, cut the breaker after import but before delivery to the tower.
local worker = bench(true)
local lift = assert(t.target_at(worker, 3, 1, "matter_conveyor"))
load_recycler(worker)
click(worker, 4, 1, "apn")
wait_for_belt(lift)
power_window.toggle(worker, "gates_master")
t.run_seconds(5)
assert(power_window.value(worker, "gates.master") == false, "breaker open past delivery time")
assert(t.target_at(worker, 3, 1, "sprite:matter_conveyor_off"), "stopped conveyor is dark")
close(worker)
click(worker, 4, 3, "recycler")
local dark = view(worker)
assert(dark.powered == false and dark.used == 30, "power loss keeps all sheets at their source")
click(worker, 2, 3, "wrench")
assert(t.hands(worker).held == "wrench")
click(worker, 4, 3, "recycler")
assert(view(worker).used == 0, "manual ejection emptied the unpowered recycler")
recovered(worker)
close(worker)
t.drop(worker)
t.tick()

-- Give any stale order time for a full recharge, import and belt trip.
click(worker, 4, 1, "apn")
power_window.toggle(worker, "gates_master")
t.run_seconds(12)
close(worker)
click(worker, 3, 1, "matter_conveyor")
local restored = view(worker)
assert(restored.powered == true and restored.connected == true, "the wire is live again")
assert(restored.queued == 0 and restored.used == 0, "no late delivery after recovery")
recovered(worker)
assert(#t.script_errors() == 0, "clean interruption and recovery")

-- This time leave the material inside the interrupted machine. The
-- unfulfilled offer goes back to the live conveyor without another click.
local retry = bench(true)
local service = assert(t.target_at(retry, 3, 1, "matter_conveyor"))
load_recycler(retry)
click(retry, 4, 1, "apn")
wait_for_belt(service)
power_window.toggle(retry, "gates_master")
t.run_seconds(5)
power_window.toggle(retry, "gates_master")
t.run_seconds(14)
close(retry)
click(retry, 3, 1, "matter_conveyor")
local delivered = view(retry)
assert(delivered.left == 30 and delivered.queued == 0, "original intake delivered once after the outage")
close(retry)
click(retry, 4, 3, "recycler")
assert(view(retry).used == 0 and t.count_items("metal") == 0, "no duplicate local stock")
assert(#t.script_errors() == 0)

-- Detonate beside a stocked lockbox. The lift holds no second copy and
-- the surviving recycler does not acquire a replacement balance.
local bomber = bench(true)
load_recycler(bomber)
t.run_seconds(12)
click(bomber, 2, 1, "matter_lockbox")
assert(view(bomber).used == 30, "all stock reached the west lockbox")
close(bomber)
click(bomber, 3, 3, "frag_grenade")
t.use_self(bomber)
t.tick()
t.throw(bomber, 2, 2)
t.run_seconds(0.5)
assert(assert(t.item_at(2, 2, "frag_grenade")).state == "armed")
for _ = 1, 2 do
    t.move(bomber, "east")
    t.run_seconds(0.3)
end
t.run_seconds(5)
assert(t.machine_at(2, 1) == nil and t.machine_at(4, 3) ~= nil)
assert(t.count_items("metal") == 1, "the destroyed tower dropped a single pile")
assert(t.stack_count(assert(t.target_at(bomber, 2, 1, "metal"))) == 30, "all thirty sheets fell on the tower tile")
assert(#t.script_errors() == 0)

-- Two scrap recipes and a partial last stack while the network is down.
-- The manual release makes separate piles, even beyond a normal stack size.
local sorter = bench(false, [[
    (2, 2, "metal"), (2, 2, "metal"), (2, 2, "metal"),
    (3, 3, "shard"), (3, 2, "machine_remains")
]])
for _, scrap in { "shard", "machine_remains" } do
    click(sorter, 3, if scrap == "shard" then 3 else 2, scrap)
    click(sorter, 4, 3, "recycler")
    assert(t.hands(sorter).held == nil, "the recycler accepts " .. scrap)
end
for _ = 1, 4 do
    click(sorter, 2, 2, "metal")
    click(sorter, 4, 3, "recycler")
end
assert(t.hands(sorter).held == "metal", "only nine sheets of the fourth stack fit")
t.drop(sorter)
t.run_ticks(3)
assert(t.stack_count(assert(t.target_at(sorter, 3, 2, "metal"))) == 21, "surplus stays in hand")
click(sorter, 4, 3, "recycler")
assert(view(sorter).used == 101, "one glass and one hundred metal")
click(sorter, 2, 3, "wrench")
click(sorter, 4, 3, "recycler")
assert(view(sorter).used == 0, "manual release empties every counter")
assert(t.stack_count(assert(t.target_at(sorter, 4, 3, "metal"))) == 100)
assert(t.stack_count(assert(t.target_at(sorter, 4, 3, "glass"))) == 1)
assert(#t.script_errors() == 0)
