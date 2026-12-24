-- The shipped shuttle yard, as a player finds it with nothing to edit: a lit
-- hall between two pads in the snow, and a courier that lands by itself.
t.world_file("shuttle_yard.ron", 0, "free_build")
assert(t.environment().id == "cryo_hydrocarbon")
local player = t.join()
t.run_seconds(1)

local x, y = t.pos(player)
assert(y == 28 and (x == 15 or x == 16), `the round starts in the ground concourse, at ({x}, {y})`)
-- Someone in the upper hall sees its lights. A light running on its own cell
-- reaches a tile and a half; on the mains it reaches six.
local upstairs = t.join()
t.staff_edit({ Move = { target = t.body_id(upstairs), pos = { x = 15, y = 6, z = 2 } } })
t.run_seconds(1)
local function lit(): ()
    local bright: { [number]: boolean } = {}
    for _, source in t.light_sources(upstairs) do
        if source[2] == 4 and source[3] == 6 then
            bright[tonumber(source[1]) or 0] = true
        end
    end
    for _, column in { 7, 15, 23 } do
        assert(assert(t.light_at(column, 25)).lit, `the ground light at {column} burns`)
        assert(assert(t.store_at(column, 25)).fed, `and it is on the mains`)
        assert(bright[column], `the upper light at {column} is on the mains too`)
    end
end
lit()
assert(assert(t.door_at(26, 27)).powered and assert(t.door_at(29, 27)).powered, "the lock has power")
for _, column in { 11, 21 } do
    assert(t.target_at(player, column, 29, "berth_console"), `the console at {column} is in view`)
end

local function snow_on(column: number, row: number): boolean
    for _, part in t.seen_matter(player, column, row) do
        if part.phase == "solid" then
            return true
        end
    end
    return false
end
assert(snow_on(15, 32), "snow lies between the pads from the start")
assert(not assert(t.door_at(20, 30)).latches.bolted, "the liner waits at B with its hatch free")

local function walk(direction: "north" | "south" | "east" | "west", steps: number): ()
    for _ = 1, steps do
        t.move(player, direction)
        t.run_seconds(0.4)
    end
end
walk("west", x - 10)
t.run_seconds(9)
assert(snow_on(10, 31), "the first flurry covers pad A before the courier lands")
local moves = t.ledger_rows("region_moved")
assert(#moves == 1 and moves[1].placement == "arrivals" and moves[1].target_site == "transit_a")

t.run_seconds(15)
moves = t.ledger_rows("region_moved")
assert(#moves == 2 and moves[2].target_site == "apron_a", "the courier lands on pad A")

-- The other service answers its console.
walk("north", 1)
walk("east", 11)
walk("south", 1)
t.click(player, 21, 29, (assert(t.target_at(player, 21, 29, "berth_console"))))
t.run_seconds(8)
moves = t.ledger_rows("region_moved")
assert(#moves == 3 and moves[3].placement == "departures", "the liner takes off from pad B")
assert(#t.ledger_rows("region_move_refused") == 0, "with nothing in either ship's way")
assert(t.door_at(10, 30), "its hatch stands at the gangway")
lit()
assert(#t.script_errors() == 0, "no handler failed")
