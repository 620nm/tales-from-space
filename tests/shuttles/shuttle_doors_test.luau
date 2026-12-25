local bench = require("@helpers/shuttle_bench")
local timings = t.content_module("shuttles/timings") :: any

-- The doors shut on whoever stands in them just before a launch, as an airlock
-- without its safeties does, and nobody in a doorway changes when a ship leaves.
local function place(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(2)
end

local function moves(): number
    return #t.ledger_rows("region_moved")
end

local function brute(player: number): number
    local parts = assert(t.parts(player)) :: any
    return parts.chest.brute
end

type Departure = { caller: number, first: number, second: number, ticks: number, crate: number }

-- Both doors stand open when the ship is called. Two people wait in the hall, or
-- in the two doorways with a crate behind them. The caller opens the gangway
-- again whenever it shuts, in both cases.
local function departure(in_the_way: boolean, gets_back: boolean?): Departure
    local caller = bench.world("b", 9, 13)
    local first, second = t.join(), t.join()
    place(caller, 7, 19)
    bench.use(caller, 7, 20, "airlock")
    t.run_seconds(0.75)
    place(caller, 7, 20)
    bench.use(caller, 7, 21, "shuttle_hatch")
    t.run_seconds(0.75)
    place(first, if in_the_way then 7 else 6, if in_the_way then 21 else 19)
    place(second, if in_the_way then 7 else 5, if in_the_way then 20 else 19)
    place(caller, 8, 19)
    local made: any = t.staff_edit({
        Spawn = { kind = "structure", prototype = "crate", pos = { x = if in_the_way then 7 else 5, y = if in_the_way then 22 else 18, z = 0 } },
    })
    bench.use(caller, 8, 20, "berth_console")
    local ticks = 0
    while moves() == 0 and ticks < 20 * t.tick_hz() do
        if ticks % 5 == 0 and not assert(t.door_at(7, 20)).open then
            t.click(caller, 7, 20, assert(t.target_at(caller, 7, 20, "airlock")))
        end
        if gets_back and #t.ledger_rows("lunatic/tfs:door_crushed") == 2 and assert(t.door_at(7, 20)).open then
            gets_back = false
            t.staff_edit({ Move = { target = t.body_id(second), pos = { x = 7, y = 20, z = 0 } } })
        end
        t.run_ticks(1)
        ticks += 1
    end
    assert(not gets_back, "the gangway was open again before the launch")
    bench.clean()
    return { caller = caller, first = first, second = second, ticks = ticks, crate = assert(tonumber(made.entity)) }
end

local empty = departure(false)
assert(#t.ledger_rows("lunatic/tfs:door_crushed") == 0)
local held = departure(true)
assert(held.ticks == empty.ticks, `{held.ticks} ticks with people in the doors, {empty.ticks} without`)
assert(held.ticks <= (timings.IGNITION_SECONDS + 0.2) * t.tick_hz(), "and on time")

-- Each of them is hurt once, floored and named with whoever called the ship.
local launched = t.ledger_rows("region_moved")[1].tick
local rows = t.ledger_rows("lunatic/tfs:door_crushed") :: any
assert(#rows == 2, `one row each, not {#rows}`)
for _, row in rows do
    assert(row.tick < launched and row.fields.shut_by ~= nil and row.fields.shut_by_name ~= nil)
end
assert(rows[1].fields.body ~= rows[2].fields.body and rows[1].fields.door ~= rows[2].fields.door)
for _, player in { held.first, held.second } do
    assert(brute(player) == 20, `tg's twenty brute, not {brute(player)}`)
    local body = assert(t.body(player))
    assert(body.animate and body.posture == "lying")
end
assert(brute(held.caller) == 0, "the bystander is not hurt")
assert(table.find(t.sounds(held.caller), "scream") ~= nil, "the scream is heard")
local told = table.concat(t.messages(held.caller), " ")
assert(string.find(told, "crushing them", 1, true) and string.find(told, "screams!", 1, true), told)
local felt = table.concat(t.messages(held.second), " ")
assert(string.find(felt, "closes on you", 1, true), felt)
local stain = t.decals_at(7, 20)[1]
assert(stain and stain.decal == "blood", "blood where the gangway shut")

-- They end up on the side they were nearer to, and the crate with the first.
local first_x, first_y = t.pos(held.first)
local cabin_x, cabin_y = bench.aloft(7, 23)
assert(first_x == cabin_x and first_y == cabin_y, `whoever stood in the hatch is in the cabin, not at {first_x},{first_y}`)
local second_x, second_y = t.pos(held.second)
assert(second_x == 7 and second_y == 19, `whoever stood in the gangway is in the hall, not at {second_x},{second_y}`)
local crate_at: any = t.inspect(held.crate, "Position") :: any
assert(crate_at.x == cabin_x and crate_at.y >= cabin_y, `the crate is out of the hatch too, not at {crate_at.x},{crate_at.y}`)

-- The gangway is shut behind the ship. They are up again ten seconds later.
t.run_seconds(3)
local gangway = assert(t.door_at(7, 20))
assert(not gangway.open and gangway.latches.bolted, "the gangway is shut behind the ship")
assert(assert(t.body(held.second)).posture == "lying")
t.run_seconds(10)
assert(assert(t.body(held.second)).posture == "standing", "and no longer")
assert(#t.ledger_rows("lunatic/tfs:door_crushed") == 2)

-- Somebody back in the doorway when it is opened again is moved, not hurt twice.
local stubborn = departure(true, true)
assert(stubborn.ticks == empty.ticks, `{stubborn.ticks} ticks, not {empty.ticks}`)
t.run_seconds(3)
assert(#t.ledger_rows("lunatic/tfs:door_crushed") == 2 and brute(stubborn.second) == 20)
local back_x, back_y = t.pos(stubborn.second)
assert(back_x == 7 and back_y == 19, `out of the doorway again, not at {back_x},{back_y}`)

-- A heap on the tile hides nobody from the door: more than one answer to a query
-- can list.
local HEAP = 300
local buried = bench.world("b", 9, 13)
local under = t.join()
place(under, 7, 19)
bench.use(under, 7, 20, "airlock")
t.run_seconds(0.75)
for _ = 1, HEAP do
    t.staff_edit({ Spawn = { kind = "item", prototype = "card", pos = { x = 7, y = 20, z = 0 } } })
end
place(under, 7, 20)
bench.use(buried, 8, 20, "berth_console")
while moves() == 0 do
    t.run_ticks(1)
end
bench.clean()
assert(#t.ledger_rows("lunatic/tfs:door_crushed") == 1 and brute(under) == 20, "the door finds them under the cards")
local under_x, under_y = t.pos(under)
assert(under_x == 7 and under_y == 19, `and they are out of the doorway, not at {under_x},{under_y}`)
assert(not assert(t.door_at(7, 20)).open, "so the gangway shuts")
