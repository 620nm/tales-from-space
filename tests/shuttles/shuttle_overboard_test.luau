-- Nobody stays in the air beside a ship. Over a world they come down under it,
-- hurt, and lie where the ship is about to land; in space they drift away.
local bench = require("@helpers/shuttle_bench")
local timings = t.content_module("shuttles/timings") :: any
local GATE_X, GATE_Y = 7, 21

local function place(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 2 } } })
    t.run_ticks(2)
end

local function crate_at(x: number, y: number, z: number): number
    local made: any = t.staff_edit({ Spawn = { kind = "structure", prototype = "crate", pos = { x = x, y = y, z = z } } })
    return assert(tonumber(made.entity))
end

local function fill(west: number, east: number, north: number, south: number, z: number): { number }
    local crates: { number } = {}
    for y = north, south do
        for x = west, east do
            crates[#crates + 1] = crate_at(x, y, z)
        end
    end
    return crates
end

local function overboard(): { any }
    return t.ledger_rows("lunatic/tfs:overboard") :: any
end

local function until_overboard(count: number, limit_seconds: number): any
    for _ = 1, limit_seconds * t.tick_hz() do
        if #overboard() >= count then
            break
        end
        t.run_ticks(1)
    end
    assert(#t.script_errors() == 0, if t.script_errors()[1] then t.script_errors()[1].why else "")
    assert(#overboard() >= count, `only {#overboard()} went overboard`)
    -- A row spells its whole numbers as text.
    local fields = overboard()[count].fields
    return {
        who = fields.who,
        mind = fields.mind,
        ship = fields.ship,
        placement = fields.placement,
        fate = fields.fate,
        x = assert(tonumber(fields.x)),
        y = assert(tonumber(fields.y)),
        z = assert(tonumber(fields.z)),
        levels = assert(tonumber(fields.levels)),
    }
end

-- The air of the world outside rushes in at whoever walks out against it.
local function walks_out(player: number, count: number): any
    for _ = 1, 20 do
        if #overboard() >= count then
            break
        end
        t.move(player, "north")
        t.run_ticks(4)
    end
    return until_overboard(count, 0)
end

-- The courier comes down from the upper terminal by itself, its hatch at (7, 6)
-- there. Three stand behind it, the last with a crate in tow.
bench.world("a", 7, 11)
local early, rider, porter = t.join(), t.join(), t.join()
place(early, 7, 7)
place(rider, 7, 8)
place(porter, 7, 9)
local cargo = crate_at(7, 10, 2)
t.run_ticks(2)
-- Lockers fill all the ground that a first look would find beyond the edge.
fill(5, 9, 47, 49, 0)
-- No terminal fallback for the crate. It must get its look at the ground.
fill(5, 9, 3, 5, 2)
t.pull(porter, 7, 10, assert(t.target_at(porter, 7, 10, "crate")))
bench.crossing(20)
local hatch_x, hatch_y = bench.aloft(GATE_X, GATE_Y)
local x, y = t.pos(early)
assert(x == hatch_x and y == hatch_y + 1, `they stand behind the hatch, at {x},{y}`)

-- The hatch gives way while the ship is still beyond the edge of the map below.
-- Whoever leaves there comes down on the last of its ground.
t.run_seconds(timings.TAKEOFF_SECONDS + 0.2)
assert(t.destroy(assert(t.target_at(early, hatch_x, hatch_y, "shuttle_hatch"))) == nil)
local far = walks_out(early, 1)
assert(far.mind and far.fate == "fell" and far.z == 0 and far.y == 46, `the far edge: {far.x},{far.y},{far.z}`)

-- The next one leaves as it comes in over the pad, still behind its berth.
t.run_seconds(1.5)
local fallen = walks_out(rider, 2)
assert(fallen.mind and fallen.ship == "courier" and fallen.placement == "arrivals" and fallen.fate == "fell")
assert(fallen.z == 0 and fallen.levels > 1, `down to the ground: level {fallen.z} after {fallen.levels}`)
assert(math.abs(fallen.x - GATE_X) <= 3 and fallen.y >= GATE_Y and fallen.y < GATE_Y + 11, `onto the pad: {fallen.x},{fallen.y}`)
x, y = t.pos(rider)
assert(x == fallen.x and y == fallen.y, "and stays there")
local body = assert(t.body(rider))
assert(body.posture == "lying" and body.health < body.max_health, "hurt and floored")

-- What someone tows comes down with them.
local porter_fell = walks_out(porter, 3)
assert(porter_fell.mind and porter_fell.fate == "fell")
local crate = until_overboard(4, 1)
assert(crate.who == cargo and crate.fate == "fell" and crate.ship == "courier", "the towed crate lands")
assert(not crate.mind and crate.z == porter_fell.z)
assert(math.abs(crate.x - porter_fell.x) <= 2 and math.abs(crate.y - porter_fell.y) <= 2, "beside each other")

-- Then the ship lands on whoever is under it.
for _ = 1, timings.LANDING_SECONDS * t.tick_hz() do
    if #t.ledger_rows("region_moved") == 2 then
        break
    end
    t.run_ticks(1)
end
t.run_ticks(3)
local crushed = t.ledger_rows("lunatic/tfs:crushed")
assert(#crushed == 1, `{#crushed} crushed`)
bench.clean()

-- Where there is no room below at all they are set down at the ship's own
-- terminal, the dead as well. While that is full to the door a loose thing is
-- gone, and people wait, until somebody makes room.
bench.world("a", 7, 11, { pit = true })
local bearer, mover = t.join(), t.join()
place(bearer, 7, 7)
place(mover, 7, 9)
local lost_crate = crate_at(7, 8, 2)
-- The pad, the roof of the hall before it, and the hall upstairs.
fill(4, 10, GATE_Y, GATE_Y + 10, 0)
fill(4, 10, GATE_Y - 4, GATE_Y - 1, 1)
local heap = fill(5, 9, 3, 5, 2)
t.run_ticks(2)
t.pull(bearer, 7, 8, assert(t.target_at(bearer, 7, 8, "crate")))
bench.crossing(20)
t.run_seconds(timings.TAKEOFF_SECONDS + 0.2)
assert(t.destroy(assert(t.target_at(bearer, hatch_x, hatch_y, "shuttle_hatch"))) == nil)
for _ = 1, 12 do
    t.move(bearer, "north")
    t.move(mover, "north")
    t.run_ticks(4)
end
assert(#t.script_errors() == 0)
local gone_crate = until_overboard(1, 2)
assert(gone_crate.fate == "gone" and gone_crate.who == lost_crate, `{gone_crate.who} is {gone_crate.fate}`)
assert(#overboard() == 1, "nobody else has found room")
-- One of them dies out there, and then there is room for both.
local dead = t.body_id(bearer)
assert(t.staff_action(mover, "lunatic/tfs:body_kill", { target = dead }).ok)
t.run_seconds(3)
assert(#overboard() == 1, "they wait for longer than any first try")
for index = 2, 3 do
    assert(t.destroy(heap[index]) == nil)
end
until_overboard(3, 6)
local seen_dead = false
for index = 2, 3 do
    local down = until_overboard(index, 0)
    assert(down.fate == "terminal" and down.levels == 0 and down.z == 2, `{down.fate} at {down.x},{down.y},{down.z}`)
    assert(down.y == 3 and (down.x == 6 or down.x == 7), "where the room was made")
    seen_dead = seen_dead or down.who == dead
end
assert(seen_dead, "the dead too")
assert(#overboard() == 3)

-- In space there is no ground to come to.
bench.world("a", 7, 11, { space = true })
local lost = t.join()
place(lost, 7, 7)
bench.crossing(20)
t.run_seconds(1)
assert(t.destroy(assert(t.target_at(lost, hatch_x, hatch_y, "shuttle_hatch"))) == nil)
local gone = walks_out(lost, 1)
assert(gone.fate == "adrift" and gone.levels == 0)
local health = assert(t.body(lost)).health
local from_x, from_y = t.pos(lost)
t.run_seconds(1)
x, y = t.pos(lost)
assert(x ~= from_x or y ~= from_y, "they drift on")
assert(health == assert(t.body(lost)).max_health, "the fall itself hurts nobody")
assert(#overboard() == 1)
