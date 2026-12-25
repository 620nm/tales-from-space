-- The shipped shuttle yard, as a player finds it with nothing to edit: a lit
-- hall between the pads in the snow, a courier and a tanker that land by
-- themselves, and what it takes to build onto a ship.
local ui_controls = require("@helpers/ui_controls")

t.world_file("shuttle_yard.ron", 0, "free_build")
assert(t.environment().id == "cryo_hydrocarbon")

local function moves_of(placement: string): { any }
    local own: { any } = {}
    for _, row in t.ledger_rows("region_moved") :: any do
        if row.placement == placement then
            own[#own + 1] = row
        end
    end
    return own
end

-- With nobody in the round no ship sets out, however long that lasts.
t.run_seconds(25)
assert(#t.ledger_rows("region_moved") == 0, "the first landing waits for somebody to see it")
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
-- Twenty-two tiles are too far for a headset alone.
for _, crew in { player, upstairs } do
    t.give(crew, "headset")
end
t.messages(player)
t.say(upstairs, ";any ship in sight")
t.run_ticks(4)
assert(table.find(t.messages(player), "any ship in sight"), "the tower in the ground hall carries the call")
t.drop(player)
assert(assert(t.door_at(26, 27)).powered and assert(t.door_at(29, 27)).powered, "the lock has power")
assert(t.target_at(player, 11, 29, "berth_console"), "the console at A is in view")

local function snow_on(column: number, row: number): boolean
    for _, part in t.seen_matter(player, column, row) do
        if part.phase == "solid" then
            return true
        end
    end
    return false
end
assert(snow_on(15, 32), "snow lies between the pads from the start")
assert(not assert(t.door_at(30, 43)).latches.bolted, "the liner waits at B with its hatch free")

local function walk(direction: "north" | "south" | "east" | "west", steps: number): ()
    for _ = 1, steps do
        t.move(player, direction)
        t.run_seconds(0.4)
    end
end
walk("west", x - 10)
t.run_seconds(9)
assert(snow_on(10, 31), "the first flurry covers pad A before the courier lands")
local moves = moves_of("arrivals")
assert(#moves == 1 and moves[1].target_site == "flight")

t.run_seconds(15)
moves = moves_of("arrivals")
assert(#moves == 2 and moves[2].target_site == "apron_a", "the courier lands on pad A")

-- The other service answers its console.
walk("north", 1)
walk("east", 11)
walk("south", 18)
walk("east", 8)
t.click(player, 29, 44, (assert(t.target_at(player, 29, 44, "berth_console"))))
t.run_seconds(8)
assert(#moves_of("departures") == 1, "the liner takes off from pad B")
assert(#t.ledger_rows("region_move_refused") == 0, "with nothing in either ship's way")
assert(t.door_at(10, 30), "its hatch stands at the gangway")
lit()

-- East along the pier the tanker has landed empty. One click sends it round.
for _ = 1, 30 * t.tick_hz() do
    if #moves_of("tanker") == 2 then
        break
    end
    t.run_ticks(1)
end
t.run_seconds(1)
walk("south", 1)
walk("east", 3)
walk("north", 1)
walk("east", 14)
x, y = t.pos(player)
assert(x == 46 and y == 45, `the pier leads on to the tanker's console, not to ({x}, {y})`)
local console = assert(t.target_at(player, 46, 44, "berth_console"))
t.click(player, 46, 44, console)
t.run_seconds(60)
moves = moves_of("tanker")
assert(#moves == 6 and moves[4].target_site == "terminal_c" and moves[6].target_site == "apron_c", `{#moves} moves of the tanker`)
local report = table.concat(assert(t.examine(player, 46, 44, console)).lines, " ")
assert(string.find(report, "Delivered to the refinery 1000 L", 1, true), report)
assert(assert(t.room_gas(48, 45, 0)).o2 > 20 and assert(t.room_gas(46, 6, 2)).o2 > 20, "both halls at its bow keep their air")
assert(#t.ledger_rows("region_move_refused") == 0, "nothing was in its way")

-- What the guide asks for lies in the hall, two of each on a rack of their own, so
-- nothing hides anything else.
for column, id in { [9] = "welder", [14] = "metal", [17] = "floor_tile", [18] = "rod", [20] = "titanium" } do
    local laid = t.items_at(column, 25, 0)
    assert(#laid == 2 and laid[1] == id and laid[2] == id, `{id} should lie at {column}, not {table.concat(laid, " ")}`)
end
assert(#t.script_errors() == 0, "no handler failed")

-- An observer is told no lamp and so sees everything lit: none where they
-- drift to, and none left over from the body they stepped out of. Back in it
-- they are told the lamps around it again.
local OBSERVER = string.format("%064x", 4101)
local observer = t.connect(OBSERVER)
t.tick()
assert(t.staff_grant(observer, "control"))
t.disconnect(observer)
observer = t.connect(OBSERVER)
t.staff_edit({ Move = { target = t.body_id(observer), pos = { x = 12, y = 43, z = 0 } } })
t.run_seconds(1)
local function told_mast(): boolean
    for _, source in t.light_sources(observer) do
        if source[1] == 10 and source[2] == 44 then
            return true
        end
    end
    return false
end
assert(told_mast(), "a body beside the stern mast is told it")
ui_controls.press(observer, "/action/0")
t.run_ticks(4)
assert(assert(t.body(observer)).plan == "observer")
assert(#t.light_sources(observer) == 0, "stepping out takes every lamp back")
for _ = 1, 14 do
    t.move(observer, "north")
    t.run_ticks(4)
end
local _, drifted = t.pos(observer)
assert(drifted <= 32 and #t.light_sources(observer) == 0, "and the hall tells the observer none")
ui_controls.press(observer, "/action/0")
t.run_ticks(4)
assert(assert(t.body(observer)).plan == "human" and told_mast(), "back in the body the mast is lit")
