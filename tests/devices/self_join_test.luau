-- A button, an air sensor, a floor drain and a scupper join the nearest access
-- point by themselves, with no cord and nobody asking. One a map author gave to an access point stays on
-- it, however near another stands, and a button nobody gave to a program still
-- says that nothing answers.
t.world(
    [==[(
    name: "self join",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "################",
                "#..............#",
                "#G......o......#",
                "################",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (2, 2, "apn"),
                (5, 1, "access_point", { "mount": "north" }),
                (12, 1, "access_point", { "mount": "north" }),
                (4, 1, "airlock_button", { "mount": "north" }),
                (6, 1, "air_sensor", { "mount": "north" }),
                (7, 1, "airlock_button", { "mount": "north" }),
                (8, 1, "air_sensor", { "mount": "north" }),
                (10, 1, "floor_drain"),
                (11, 1, "scupper", { "mount": "north" }),
            ],
            links: [(12, 1, 7, 1), (12, 1, 8, 1)],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    0
)
local p = t.join()
t.run_seconds(6)

-- The tile of what the thing on `x` last joined, and how often it joined.
local function joined(x: number): (string?, number)
    local tiles: { [string]: string } = {}
    local parent: string? = nil
    local times = 0
    for _, row in t.ledger_rows("link_accepted") do
        local at = row.at :: any
        local tile = `{at[1] or at.x},{at[2] or at.y}`
        tiles[row.child :: string] = tile
        if tile == `{x},1` then
            parent = row.parent :: string
            times += 1
        end
    end
    return if parent == nil then nil else tiles[parent], times
end

local function check(when: string): ()
    for _, want in { { 4, "5,1" }, { 6, "5,1" }, { 7, "12,1" }, { 8, "12,1" }, { 10, "12,1" }, { 11, "12,1" } } do
        local parent, times = joined(want[1] :: number)
        assert(parent == want[2], `{when}: the one at {want[1]} is on {parent}`)
        assert(times == 1, `{when}: the one at {want[1]} joined {times} times`)
    end
end
check("at boot")
t.run_seconds(10)
check("later")

t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "airlock_button")))
t.run_seconds(0.5)
local heard = table.concat(t.messages(p), " | ")
assert(string.find(string.lower(heard), "nothing answers", 1, true) ~= nil, "nobody answers: " .. heard)
