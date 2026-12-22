-- The network router's face (fixtures/network_router.luau): its access points
-- take the eight units in the order their links say. A unit's green lamp is
-- lit while that access point is online; its yellow one blinks, 0.2 s on and
-- 0.2 s off, for what the access point passes up, one blink waiting at most.
local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")

local UNIT_NAMES = { "l1", "l2", "l3", "l4", "r1", "r2", "r3", "r4" }

local POINTS = { 3, 4, 5, 6, 7, 8, 9, 10, 13 }

-- Nine access points along the north wall, and a tower under the one at
-- x = 5. The one at x = 13 is walled off from every socket, so it is joined
-- and never online. `first` lists the ones ranked ahead of reading order.
local function bench(first: { number }): (number, SpecObservedTarget)
    local rank_of: { [number]: number } = {}
    for index, x in first do
        rank_of[x] = index - 1
    end
    local points, links = {}, {}
    for _, x in POINTS do
        points[#points + 1] = `({x}, 1, "access_point", \{ "mount": "north" })`
        local rank = rank_of[x]
        links[#links + 1] = if rank == nil
            then `(7, 3, {x}, 1)`
            else `(7, 3, {x}, 1, (rank: Some({rank})))`
    end
    t.world(
        string.format(
            [==[(
    name: "router lamps",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "###############",
                "#..........##.#",
                "#G.....o...####",
                "#..........####",
                "###############",
            ],
            items: [(4, 3, "encryption_key.medical")],
            machines: [(5, 3, "transceiver.medical"), (7, 3, "network_router")],
            structures: [(4, 3, "player_spawn"), (2, 2, "apc"), %s],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            links: [(5, 1, 5, 3), %s],
        ),
    ],
    roof: [
        "...............",
        "...............",
        "...............",
        "...............",
        "...............",
    ],
)]==],
            table.concat(points, ", "),
            table.concat(links, ", ")
        ),
        0
    )
    local p = t.join()
    t.run_seconds(4.0)
    t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "encryption_key.medical")))
    t.run_ticks(2)
    return p, assert(t.target_at(p, 7, 3, "network_router"), "the router")
end

local function lit(p: number, router: SpecObservedTarget, layer: string): boolean
    return table.find(t.layers(p, router), layer) ~= nil
end

local function greens(p: number, router: SpecObservedTarget): string
    local out = {}
    for _, unit in UNIT_NAMES do
        if lit(p, router, `network_router_led_{unit}_lower`) then
            out[#out + 1] = unit
        end
    end
    return table.concat(out, ",")
end

-- Each unit's yellow blinks over `seconds`, with every blink's length checked.
local function watch(p: number, router: SpecObservedTarget, seconds: number): { [string]: number }
    local half_ticks = math.floor(0.2 * t.tick_hz() + 0.5)
    local blinks: { [string]: number } = {}
    local run: { [string]: number } = {}
    for _ = 1, math.floor(seconds * t.tick_hz()) do
        for _, unit in UNIT_NAMES do
            if lit(p, router, `network_router_led_{unit}_upper`) then
                run[unit] = (run[unit] or 0) + 1
            elseif run[unit] ~= nil then
                assert(run[unit] == half_ticks, `{unit} stays lit {run[unit]} ticks`)
                blinks[unit] = (blinks[unit] or 0) + 1
                run[unit] = nil
            end
        end
        t.tick()
    end
    return blinks
end

local function only(blinks: { [string]: number }, unit: string, count: number): ()
    for _, name in UNIT_NAMES do
        local want = if name == unit then count else 0
        local got = blinks[name] or 0
        assert(got == want, `{name} blinks {want} times, got {got}`)
    end
end

-- Ranked first, the tower's access point has the first unit; the dead one is
-- second and holds a dark unit.
local p, router = bench({ 5, 13 })
assert(lit(p, router, "network_router_screen"), "a powered rack runs its screen")
assert(greens(p, router) == "l1,l3,l4,r1,r2,r3,r4", `the second unit is dead: {greens(p, router)}`)
only(watch(p, router, 1.0), "l1", 0)

t.say(p, ";one")
only(watch(p, router, 2.0), "l1", 1)

-- Two more lines inside the first blink leave one behind it, not two.
t.say(p, ";two")
t.run_ticks(1)
t.say(p, ";three")
t.run_ticks(1)
t.say(p, ";four")
only(watch(p, router, 2.0), "l1", 2)

-- The card carries the join, so a box torn off the wall keeps its unit.
local dead = assert(t.structure_at(13, 1), "the dead access point")
assert(t.destroy(dead.entity) == nil, "it comes off the wall")
t.run_seconds(1.0)
assert(greens(p, router) == "l1,l3,l4,r1,r2,r3,r4", `the unit is held: {greens(p, router)}`)

-- No power: the rack is dark, and nothing on it blinks.
power.cut({ { 1, 2 } }, { { 2, 2 } })
t.run_ticks(4)
assert(table.concat(t.layers(p, router), ",") == "network_router", "a dead rack is dark")

-- Reading order gives the same access point the third unit.
p, router = bench({})
t.say(p, ";five")
only(watch(p, router, 2.0), "l3", 1)

-- Somebody at the rack puts it first, and the lamps follow. A shut panel
-- offers no order to change.
local function order_of(): { unknown }?
    local orders = ui_controls.record(assert(t.ui(p), "the rack's panel")).orders
    return if orders == nil
        then nil
        else ui_controls.array(ui_controls.record(ui_controls.array(orders)[1]).items)
end
t.move(p, "north")
t.run_ticks(6)
for _ = 1, 2 do
    t.move(p, "east")
    t.run_ticks(6)
end
t.click(p, 7, 3, assert(t.target_at(p, 7, 3, "network_router")))
t.tick()
assert(order_of() == nil, "a shut panel has no order")
ui_controls.toggle(p, "link_lock")
t.tick()
local tower = ui_controls.text(assert(order_of(), "an open one has")[3])
for _ = 1, 2 do
    ui_controls.press(p, `/toggle/link_drop/{tower}/up`)
    t.tick()
end
assert(assert(order_of())[1] == tower, "two steps up from the third place")
local moves = t.ledger_rows("link_reordered")
assert(#moves == 2 and moves[2].child == tower and moves[2].place == 1, "each step is on the record")
t.say(p, ";five again")
only(watch(p, router, 2.0), "l1", 1)

-- Last of nine, it has no unit to blink.
p, router = bench({ 3, 4, 6, 7, 8, 9, 10, 13 })
t.say(p, ";six")
only(watch(p, router, 2.0), "l1", 0)
assert(#t.script_errors() == 0, "no script errors")
