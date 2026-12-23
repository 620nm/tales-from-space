-- The cell in a box is the box's store, and what a room draws comes out of
-- the cell itself. So a cell taken out holds what the room left in it, by
-- whichever road it leaves: here the part exchanger, which swaps in a better
-- one over a box with its lock open and is refused by one that is shut
-- (content/items/tools/part_replacer.luau).
t.world(
    [==[(
    name: "fitted cell",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
        'l': (composition: (components: [(component: "station_base")]), fixture: Some(Light)),
    },
    levels: [
        (
            rows: [
                "######",
                "#..o.#",
                "#..l.#",
                "######",
            ],
            structures: [
                (1, 2, "player_spawn"),
                (2, 1, "apc", { "mount": "north", "power_cell_1": "power_cell.tier_2", "charge.power_cell_1": 0.5, "l1_reserve": true }),
            ],
            items: [(1, 2, "part_replacer"), (1, 1, "battery"), (2, 2, "crowbar")],
            conduits: [
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    0
)

local p = t.join()
t.run_ticks(5)

local function use(x: number, y: number, id: string): string
    local _ = t.messages(p)
    local found = t.target_at(p, x, y, id)
    assert(found ~= nil, "no " .. id .. " in sight")
    t.click(p, x, y, found)
    t.run_ticks(5)
    return table.concat(t.messages(p), " | ")
end
local function store(): SpecStore
    return assert(t.store_at(2, 1))
end

assert(store().capacity_j == 100000, "the map fits a tier-two cell")
assert(store().charge_j <= 50000 and store().charge_j > 49000, "and opens it half full: " .. store().charge_j)

-- The room runs off the cell for a while. Nothing writes the charge but the
-- electrical pass.
t.run_seconds(60)
local spent = store().charge_j
assert(spent < 49000, "the light has drained it: " .. spent)

-- Load the exchanger with a battery and walk it over the shut box.
use(1, 2, "part_replacer")
t.swap_hands(p)
t.run_ticks(2)
use(1, 1, "battery")
t.use_on_other(p)
t.run_ticks(2)
t.swap_hands(p)
t.run_ticks(2)
assert(t.hands(p).held == "part_replacer", "the exchanger is in hand")
local said = use(2, 1, "apc")
assert(store().capacity_j == 100000, "a locked box keeps its cell")
assert(said:find("The cover is locked.", 1, true), "and says so: " .. said)

t.use_item(p, assert(t.target_at(p, 2, 1, "apc")), "secondary")
t.run_ticks(2)
spent = store().charge_j
use(2, 1, "apc")
assert(store().capacity_j == 1000000, "an open one takes the battery")
assert(store().charge_j > 990000, "with its own charge: " .. store().charge_j)
local stored = assert(t.examine_held_stored(p, 1))
assert(stored.title == "high-capacity power cell", "the old cell is in the bag: " .. stored.title)
local want = tostring((100 * spent / 100000 + 0.5) // 1) .. "%"
assert(
    table.concat(stored.lines, " "):find(want, 1, true),
    "holding what the room left, " .. want .. ": " .. table.concat(stored.lines, " ")
)
