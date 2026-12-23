-- A light is as low as the box feeding it, and no other
-- (content/lib/light_flags.luau). Two boxes stand either side of one socket:
-- the west one on its battery, the east one on the mains. The light's wire is
-- moved from one to the other, and the west box is then taken down and put
-- back up.
t.world(
    [==[(
    name: "two boxes, one light",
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
                "#..o..G#",
                "#..l...#",
                "########",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (1, 1, "apc", { "mount": "north", "l1_reserve": true }),
                (4, 1, "apc", { "mount": "north", "l1_reserve": true }),
            ],
            items: [(3, 2, "wirecutters"), (2, 2, "cable_coil"), (5, 2, "crowbar"), (4, 2, "cable_coil")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    0
)

local p = t.join()
t.run_seconds(6)
local function power(): number
    local lamp = assert(t.light_at(3, 2))
    assert(lamp.emits, "the light burns")
    return lamp.power
end
local function take(x: number, y: number, id: string)
    t.click(p, x, y, assert(t.target_at(p, x, y, id)))
    t.run_ticks(5)
    assert(t.hands(p).held == id, "expected " .. id)
end
assert(math.abs(power() - 0.45) < 1e-6, "turned down by the west box: " .. power())

-- Join the east circuit on, then cut the west one off: the light is never
-- without a feed, so only the box behind it changes.
take(2, 2, "cable_coil")
for _ = 1, 2 do
    t.use_self(p)
    t.run_ticks(2)
end
t.click_tile(p, 4, 1)
t.run_seconds(1.5)
t.swap_hands(p)
t.run_ticks(2)
take(3, 2, "wirecutters")
t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "power", "l1")))
t.run_seconds(8)
assert(assert(t.store_at(1, 1)).charge_j > 0, "the west box still has its battery")
assert(power() == 1.0, "the east box is on the mains, so the light is full: " .. power())

-- Cut the mains: now the east box turns it down. Open that box, mend the
-- mains and close it. It is a new box to the light and was never low, so
-- nothing would tell the light to come back up but the feed itself.
t.swap_hands(p)
t.run_ticks(2)
t.drop(p)
t.run_ticks(2)
t.move(p, "east")
t.run_ticks(6)
t.swap_hands(p)
t.run_ticks(2)
assert(t.hands(p).held == "wirecutters", "cutters in hand")
t.click_conduit(p, 5, 1, assert(t.conduit_instance(5, 1, "power", "l2")))
t.run_seconds(7)
assert(math.abs(power() - 0.45) < 1e-6, "turned down by the east box: " .. power())
t.drop(p)
t.run_ticks(2)
t.use_item(p, assert(t.target_at(p, 4, 1, "apc")), "secondary")
t.run_ticks(10)
take(5, 2, "crowbar")
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "apc")))
t.run_ticks(5)
assert(assert(t.structure_at(4, 1)).id == "area_box", "the box is open")
t.swap_hands(p)
t.run_ticks(2)
take(4, 2, "cable_coil")
t.click_tile(p, 5, 1)
t.run_seconds(1.5)
assert(t.conduit_instance(5, 1, "power", "l2") ~= nil, "the mains are mended")
t.swap_hands(p)
t.run_ticks(2)
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "area_box")))
t.run_seconds(8)
assert(assert(t.structure_at(4, 1)).id == "apc", "and closed again")
assert(assert(t.store_at(4, 1)).fed, "on the mains")
assert(power() == 1.0, "and the light is full: " .. power())
