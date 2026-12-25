local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local helm = t.content_module("shuttles/helm") :: any
local timings = t.content_module("shuttles/timings") :: any
local HOME_SECONDS = timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS + 5

local function warnings(): number
    return #spot.rows("lunatic/tfs:landing_warned")
end

-- Not in motion, not on a building. Nobody below hears a thing of it.
local _, pilot = spot.aloft()
t.hold_direction(pilot, "north")
t.run_seconds(0.5)
spot.land(pilot)
spot.heard(pilot, "Bring the ship to rest")
t.hold_direction(pilot)
t.run_seconds(3)
spot.fly_to(pilot, 14)
t.messages(pilot)
spot.land(pilot)
spot.heard(pilot, "there is a building below")
t.run_seconds(3)
assert(warnings() == 0, "and nobody is warned")

-- What stands loose or bolted on open ground goes. A wall built there in the
-- ten seconds stays, and so does a floor: the ship climbs back and says why.
type Case = { name: string, words: string, act: () -> () }
local cases: { Case } = {
    {
        name = "wall",
        words = "Walls or floors are in the way",
        act = function()
            assert(t.set_composition(5, 42, "wall", 0))
        end,
    },
    {
        name = "floor",
        words = "Walls or floors are in the way",
        act = function()
            assert(t.set_composition(5, 42, "floor", 0))
        end,
    },
}
for index, case in cases do
    local caller, hand = spot.aloft()
    bench.aboard("structure", "locker", 8, 40)
    local height = spot.pose().height
    spot.land(hand)
    spot.until_rows("lunatic/tfs:landing_warned", 1, 5)
    t.run_seconds(3)
    case.act()
    t.messages(hand)
    t.run_seconds(timings.LANDING_WARNING_SECONDS - 2)
    spot.heard(hand, case.words)
    assert(#spot.rows("region_moved") == 1, case.name .. ": it does not come down")
    local told = bench.read(caller)
    assert(string.find(told, "Walls or floors kept it from setting down", 1, true), told)
    -- It climbs back to where it was, and its pilot flies it on.
    t.run_seconds(8)
    assert(math.abs(spot.pose().height - height) < 0.1, `{spot.pose().height}, not {height}`)
    if index == 1 then
        local y = spot.pose().y
        t.hold_direction(hand, "north")
        t.run_seconds(1)
        t.hold_direction(hand)
        t.run_seconds(3)
        assert(y - spot.pose().y > 2, "the pilot has the helm")
    end
    -- With nobody there it goes home, with the berth's own warning.
    local px, py = t.pos(hand)
    bench.stand(hand, px, py + 4)
    local home = spot.until_rows("region_moved", 2, helm.IDLE_SECONDS + HOME_SECONDS)
    assert(home.target_site == "terminal_b", tostring(home.target_site))
    assert(warnings() == 2, "two landings, two warnings")
    bench.smooth()
end

-- What may go, goes, whoever is still at the panel or whatever is left of it.
local onlooker, fourth = spot.aloft()
bench.aboard("structure", "locker", 8, 40)
bench.aboard("item", "crowbar", 6, 40)
local x, y = t.pos(fourth)
local panel = assert(t.target_at(fourth, x - 1, y - 1, "flight_panel"))
spot.land(fourth)
local warned = spot.until_rows("lunatic/tfs:landing_warned", 1, 5)
t.run_seconds(2)
assert(t.destroy(panel) == nil)
t.disconnect(fourth)
local down: any = nil
for _ = 1, 12 * t.tick_hz() do
    down = spot.rows("region_moved")[2]
    if down then
        break
    end
    t.run_ticks(1)
end
assert(down and down.target_tile, "the ship is down")
assert(down.tick - warned.tick <= (timings.LANDING_WARNING_SECONDS + 1) * t.tick_hz(), "after the warning")
bench.smooth()
assert(t.body(onlooker))
