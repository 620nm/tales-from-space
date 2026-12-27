-- Walk the rig's east lock both ways with the issued mask and the cabin's EVA gear.
local cycle = require("@helpers/airlock_cycle")

t.world_file("tholin_rig.ron", 0, "free_build")
local worker = t.join()
t.run_seconds(1)

local function walk(x: number, y: number): ()
    local from_x, from_y = t.pos(worker)
    assert(x == from_x or y == from_y, "walk one straight leg")
    for _ = 1, math.abs(x - from_x) + math.abs(y - from_y) do
        if x ~= from_x then
            t.move(worker, if x > from_x then "east" else "west")
        else
            t.move(worker, if y > from_y then "south" else "north")
        end
        t.run_seconds(1)
    end
    local at_x, at_y = t.pos(worker)
    if at_x ~= x or at_y ~= y then
        local door = assert(t.door_at(14, 6))
        local body = t.health(worker)
        error(`expected ({x},{y}), reached ({at_x},{at_y}), outer open={door.open} moving={door.moving}`
            .. ` health={body.health} controllable={body.controllable} / ` .. table.concat(t.messages(worker), " | "))
    end
end

local function click(x: number, y: number, item: string): ()
    t.click(worker, x, y, assert(t.target_at(worker, x, y, item)))
    t.run_ticks(2)
end

local _, spawn_y = t.pos(worker)
walk(4, spawn_y)
walk(4, 2)
walk(2, 2)
click(2, 1, "eva_suit")
t.equip(worker)
t.run_ticks(2)
assert(t.worn(worker).suit == "eva_suit")
click(2, 2, "oxygen_tank")
t.use_self(worker)
t.run_ticks(2)
assert(assert(t.vitals(worker)).tank, "oxygen is flowing")
t.swap_hands(worker)
t.run_ticks(2)

local function clean(x: number): ()
    local air = assert(t.room_gas(x, 6, 0))
    assert((air.hcn or 0) == 0 and (air.methane or 0) == 0 and (air.o2 or 0) > 0, `unsafe gas at {x}`)
    assert((assert(t.room_solid(x, 6, 0)).hcn or 0) == 0 and (assert(t.room_liquid(x, 6, 0)).hcn or 0) == 0)
    assert(assert(t.room_pressure(x, 6, 0)) >= 95 and assert(t.room_temperature(x, 6, 0)) >= 253.15)
end

local function check_entry(): ()
    local inner = assert(t.door_at(10, 6))
    if inner.moving or inner.open then
        local outer = assert(t.door_at(14, 6))
        assert(outer.latches.bolted and not outer.open and not outer.moving, "outside sealed before entry")
        for x = 11, 13 do
            clean(x)
        end
    end
end

walk(4, 2)
walk(4, 5)
walk(9, 5)
local since = cycle.mark()
click(9, 5, "airlock_button")
cycle.until_door(10, true, worker, since, check_entry, 2, 6)
walk(9, 6)
walk(12, 6)
since = cycle.mark()
click(13, 6, "airlock_button")
cycle.until_door(14, true, worker, since, nil, 2, 6)
local inner = assert(t.door_at(10, 6))
assert(inner.latches.bolted and not inner.open, "rig sealed during EVA")
-- The outward cycle evacuates the lock. Let the 150 kPa inrush subside
-- before trying to cross against it.
for _ = 1, 30 do
    if assert(t.room_pressure(12, 6, 0)) >= 145 then
        break
    end
    t.run_seconds(1)
end
local lock_kpa = assert(t.room_pressure(12, 6, 0))
assert(lock_kpa >= 145, ("outside did not pressurize the lock: %.2f kPa"):format(lock_kpa))
t.run_seconds(2)
walk(15, 6)
local outside = assert(t.room_gas(12, 6, 0))
assert((outside.hcn or 0) > 0 and (outside.methane or 0) > 0, "outdoor gas flooded the lock")
clean(9)

walk(13, 6)
since = cycle.mark()
click(13, 6, "airlock_button")
cycle.until_door(10, true, worker, since, check_entry, 2, 6)
walk(9, 6)
clean(9)
local body = assert(t.body(worker))
assert(body.animate and body.controllable and body.health == body.max_health, "worker returned unharmed")
