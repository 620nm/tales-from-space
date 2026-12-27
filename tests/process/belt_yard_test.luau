-- The shipped belt yard, as a player finds it: once round the loop, the lever
-- that stops it, the storeroom's load joining it under a door, and the chute's
-- load going over the edge.
local bench = require("@helpers/belt_bench")

local LOOP_TILES = 24

t.world_file("belt_yard.ron", 0, "free_build")
local p = t.join()
t.run_seconds(1)

local function on_loop(x: number, y: number): boolean
    local across, down = x >= 7 and x <= 14, y >= 3 and y <= 8
    return across and down and (x == 7 or x == 14 or y == 3 or y == 8)
end

-- ---- once round, every tile of it, and back where it began -----------
bench.put(p, 10, 3)
local seen: { [string]: boolean } = {}
local tiles, home = 0, false
for _ = 1, (LOOP_TILES + 4) * 0.2 * t.tick_hz() do
    local x, y = t.pos(p)
    assert(on_loop(x, y), `the loop let its rider off at {x},{y}`)
    local key = `{x},{y}`
    if not seen[key] then
        seen[key] = true
        tiles += 1
    elseif tiles == LOOP_TILES and x == 10 and y == 3 then
        home = true
        break
    end
    t.run_ticks(1)
end
assert(tiles == LOOP_TILES and home, `one lap passes every tile: {tiles}`)

-- ---- the lever -------------------------------------------------------
local function throw(stand_x: number, stand_y: number, x: number, y: number, name: string): ()
    bench.put(p, stand_x, stand_y)
    bench.click(p, x, y, name)
end
local function state(x: number, y: number): string?
    return assert(t.structure_at(x, y), "the control stands").state
end
assert(state(10, 9) == "forward" and state(10, 1) == "forward", "both controls show it turning")
throw(10, 10, 10, 9, "loop lever")
assert(state(10, 9) == "stopped" and state(10, 1) == "stopped", "both show it stopped")
bench.put(p, 10, 3)
t.run_seconds(1)
bench.at(p, 10, 3, "a stopped loop")
throw(10, 10, 10, 9, "loop lever")

-- ---- the storeroom line, under the door and into the loop's side -----
assert(t.item_at(23, 4, "bucket") ~= nil, "the storeroom's load waits for its button")
bench.put(p, 21, 2)
bench.click(p, 22, 1, "storeroom button")
t.run_seconds(5)
local arrived = false
for x = 7, 14 do
    for y = 3, 8 do
        if on_loop(x, y) and t.item_at(x, y, "bucket") ~= nil then
            arrived = true
        end
    end
end
assert(arrived, "the bucket rode out under the door and onto the loop")

-- ---- the chute -------------------------------------------------------
assert(t.item_at(22, 11, "screwdriver") ~= nil, "the chute waits for its lever")
throw(21, 10, 20, 10, "chute lever")
t.run_seconds(3)
assert(t.item_at(22, 11, "screwdriver") == nil, "the chute carries its load off")
-- The first crate lands under the drop, and the next waits on top of it.
assert(#t.ledger_rows("level_changed") >= 2, "a screwdriver and a crate went over the edge")
assert(#t.script_errors() == 0, "the yard runs without script errors")
