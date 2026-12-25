local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local yard = require("@helpers/shuttle_yard_spot")
local timings = t.content_module("shuttles/timings") :: any

-- Whatever becomes of the beacon once the ten seconds run, the ship comes down
-- on its tick and the people there die.
local function beacon(): number
    local all = spot.rows("body_spawned")
    assert(all[#all].plan == "landing_beacon")
    return all[#all].target
end

local function move(thing: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = thing, pos = { x = x, y = y, z = 0 } } })
end

local function comes_down(name: string, warned: any, count: number): any
    local down = spot.until_rows("region_moved", count, 14)
    assert(down.tick - warned.tick == timings.LANDING_WARNING_SECONDS * t.tick_hz(), name)
    t.run_ticks(4)
    assert(#spot.rows("lunatic/tfs:crushed") == 1, name .. ": it crushes who stayed")
    assert(#spot.rows("lunatic/tfs:landing_warned") == 1, name .. ": one warning")
    bench.clean()
    return down
end

local mishaps: { { name: string, act: (thief: number) -> () } } = {
    -- Nobody beside it sees it or has it to hand.
    {
        name = "taken",
        act = function(thief)
            bench.stand(thief, spot.X, spot.Y + 1)
            for _, id in t.items_at(spot.X, spot.Y, 0) do
                assert(id ~= "landing_beacon")
            end
            assert(not t.target_at(thief, spot.X, spot.Y, "landing_beacon"), "nobody sees it")
        end,
    },
    {
        name = "destroyed",
        act = function()
            assert(t.destroy(beacon()) == nil)
        end,
    },
    {
        name = "destroyed over and over",
        act = function()
            for _ = 1, 12 * t.tick_hz() do
                if #spot.rows("region_moved") == 2 then
                    break
                end
                t.destroy(beacon())
                t.run_ticks(1)
            end
        end,
    },
    {
        name = "dragged off",
        act = function()
            move(beacon(), 1, 2)
        end,
    },
    {
        name = "in a locker",
        act = function(thief)
            bench.aboard("structure", "locker", 1, 45)
            move(beacon(), 1, 45)
            bench.stand(thief, 1, 46)
            local locker = assert(t.target_at(thief, 1, 45, "locker"))
            t.click(thief, 1, 45, locker)
            t.run_ticks(3)
            move(beacon(), 1, 45)
            t.click(thief, 1, 45, locker)
            t.run_ticks(3)
            assert(#spot.rows("container_closed") > 0, "the locker is shut on it")
            bench.stand(thief, spot.UNDER_X, spot.UNDER_Y)
        end,
    },
}
for _, case in mishaps do
    local _, pilot = spot.aloft()
    local victim = t.join()
    bench.stand(victim, spot.UNDER_X, spot.UNDER_Y)
    spot.land(pilot)
    local warned = spot.until_rows("lunatic/tfs:landing_warned", 1, 5)
    t.run_seconds(1)
    case.act(victim)
    comes_down(case.name, warned, 2)
end

-- Taken along by another ship to a map of its own. The liner points south and
-- lands so, beside the courier that rests on the same map.
local caller, pilot = yard.aloft()
local victim = t.join()
yard.stand(victim, yard.X, yard.Y)
local function courier_moves(): number
    local count = 0
    for _, row in spot.rows("region_moved") do
        count += if row.placement == "arrivals" then 1 else 0
    end
    return count
end
if courier_moves() % 2 == 1 then
    for _ = 1, 60 * t.tick_hz() do
        if courier_moves() % 2 == 0 then
            break
        end
        t.run_ticks(1)
    end
    t.run_seconds(8)
end
local left = courier_moves()
t.click(caller, 11, 29, assert(t.target_at(caller, 11, 29, "berth_console")))
t.run_seconds(1)
local before = #spot.rows("lunatic/tfs:landing_warned")
spot.land(pilot)
local warned = spot.until_rows("lunatic/tfs:landing_warned", before + 1, 5)
for _ = 1, 8 * t.tick_hz() do
    if courier_moves() > left then
        break
    end
    move(beacon(), 10, 34)
    t.run_ticks(1)
end
assert(courier_moves() > left, "the courier leaves with it")
assert(warned.fields.placement == "departures" and warned.fields.site == "spot_b")
local down: any = nil
for _ = 1, 14 * t.tick_hz() do
    local all = spot.rows("region_moved")
    if all[#all].placement == "departures" then
        down = all[#all]
        break
    end
    t.run_ticks(1)
end
assert(down and down.tick - warned.tick == timings.LANDING_WARNING_SECONDS * t.tick_hz(), "on its tick all the same")
assert(down.target_tile.turns == 2, "it points south as it flew")
t.run_ticks(4)
local crushed = spot.rows("lunatic/tfs:crushed")
assert(#crushed == 1 and crushed[1].fields.placement == "departures")
-- Each ship answers for its own dead: the courier lands while the liner lies there.
t.run_seconds(15)
t.click(caller, 11, 29, assert(t.target_at(caller, 11, 29, "berth_console")))
local second = t.join()
yard.stand(second, 10, 34)
for _ = 1, 60 * t.tick_hz() do
    if #spot.rows("lunatic/tfs:crushed") == 2 then
        break
    end
    t.run_ticks(1)
end
crushed = spot.rows("lunatic/tfs:crushed")
assert(#crushed == 2 and crushed[2].fields.placement == "arrivals" and crushed[2].fields.site == "apron_a", "the courier's own dead")
bench.clean()
