-- The courier comes down against the liner, wall to wall on open snow. A hole in
-- both walls joins the cabins. When the courier leaves, the liner keeps its
-- people, its power and its air, less what the hole lets out from then on.
local pair = require("@helpers/shuttle_pair")
local timings = t.content_module("shuttles/timings") :: any
-- The hole: the liner's east wall, the courier's west wall beside it, two rows.
local LINER, COURIER = 15, 16
local ROW, NEXT_ROW = 53, 54
-- Two people are in the middle of a step through the hole as the courier leaves.
local STEP_TICKS_BEFORE = 1

local caller, pilots = pair.aloft()
pair.fly_to(pilots.b, "b", { x = 11, y = 52 })
pair.land(pilots.b)
t.run_seconds(timings.LANDING_SECONDS + 4)
local made: any = t.staff_edit({
    Spawn = { kind = "machine", prototype = "photocopier", pos = { x = 12, y = NEXT_ROW, z = 0 } },
})
local copier = assert(tonumber(made.entity))
pair.fly_to(pilots.a, "a", { x = 19, y = 53 })
pair.land(pilots.a)
t.run_seconds(timings.LANDING_SECONDS + 4)
local down = pair.moves("a")[#pair.moves("a")]
assert(down.target_tile and down.target_tile.x == 19 and down.target_tile.y == 48, "the hulls touch")
for y = ROW, NEXT_ROW do
    for x = LINER, COURIER do
        assert(t.set_composition(x, y, "plating", 0, "open"))
    end
end

local function oxygen(x: number): number
    local gas = assert(t.room_gas(x, ROW), `a room at {x}`)
    return gas.o2 or 0
end

t.run_seconds(5)
assert(math.abs(oxygen(14) - oxygen(18)) < 0.5, "one air in both cabins")
assert(t.inspect(copier, "Corded") == true, "the copier is plugged in")
local stays, edge, goes, boards, leaves = t.join(), t.join(), t.join(), t.join(), t.join()
pair.stand(stays, 11, NEXT_ROW)
pair.stand(goes, 18, NEXT_ROW)
pair.stand(boards, LINER, ROW)
pair.stand(leaves, COURIER, NEXT_ROW)
pair.stand(edge, 14, NEXT_ROW)

local before = #pair.moves("a")
pair.call(caller, "a")
t.run_ticks(timings.IGNITION_SECONDS * t.tick_hz() - STEP_TICKS_BEFORE)
assert(#pair.moves("a") == before)
local was = oxygen(12)
t.move(boards, "east")
t.move(leaves, "west")
t.run_ticks(STEP_TICKS_BEFORE + 1)
assert(#pair.moves("a") == before + 1, "it leaves on its tick")

local function where(player: number): string
    local x, y = t.pos(player)
    assert(assert(t.body(player)).animate, "nobody is hurt")
    return `{x},{y}`
end
local function check(places: { [number]: string }): ()
    for player, place in places do
        assert(where(player) == place, `{where(player)}, not {place}`)
    end
end
-- Each has the tile the step was going to, on the ship that tile belongs to. In
-- the air the courier's tiles count from its own map.
check({ [stays] = "11,54", [edge] = "14,54", [goes] = "13,16", [boards] = "11,15", [leaves] = "15,54" })
assert(oxygen(12) == was, "the liner has the air it had")
assert(not t.exposed(12, ROW) and oxygen(COURIER) == 0, "and beside it is open air")
t.run_seconds(4)
assert(oxygen(14) < 0.7 * was and oxygen(14) > 0, `the hole lets the air out, {oxygen(14)} of {was}`)
assert(t.inspect(copier, "Corded") == true, "the liner has its power")
for _, player in { stays, edge, goes, boards, leaves } do
    where(player)
end
assert(#pair.rows("lunatic/tfs:crushed") == 0 and #pair.rows("lunatic/tfs:overboard") == 0)

-- With its wall open it goes home as well, with whoever is aboard.
pair.call(caller, "b")
t.run_seconds(timings.IGNITION_SECONDS + 1)
assert(pair.moves("b")[#pair.moves("b")].target_site == "flight_liner", "the liner leaves")
for _, player in { stays, edge, leaves } do
    assert(where(player) ~= "11,54" and select(2, t.pos(player)) < 30, `aboard, not at {where(player)}`)
end
pair.clean()
