local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local yard = require("@helpers/shuttle_yard_spot")
local ui_controls = require("@helpers/ui_controls")
local helm = t.content_module("shuttles/helm") :: any
local timings = t.content_module("shuttles/timings") :: any
local HOME_SECONDS = timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS + 5

local function warnings(): number
    return #spot.rows("lunatic/tfs:landing_warned")
end

-- Not in motion, not on a pad. Nobody below hears a thing of it.
type Area = { x: number, y: number, width: number, height: number }
local function tiles(areas: { Area }): number
    local sum = 0
    for _, area in areas do
        sum += area.width * area.height
    end
    return sum
end

-- The picture leaves the ship out, and the panel draws its deck on the ground: the
-- liner's nine by thirteen without its cut corners.
local _, pilot = spot.aloft()
local view = spot.panel(pilot)
assert(#view.deck <= 8 and #view.blocked == 0 and view.ground_level == 0, `{#view.deck} areas`)
assert(tiles(view.deck) > 90 and tiles(view.deck) < 117, `{tiles(view.deck)} tiles`)
local beats, last = 0, view.beat
for _ = 1, 4 * t.tick_hz() do
    t.run_ticks(1)
    local beat = spot.panel(pilot).beat
    beats += if beat ~= last then 1 else 0
    last = beat
end
assert(beats == 4, `the outline pulses, {beats} changes in four seconds`)
assert(spot.below(pilot) == "free", tostring((spot.below(pilot))))
t.hold_direction(pilot, "north")
t.run_seconds(0.5)
assert(spot.below(pilot) == nil, "nothing is said of it in motion")
-- Pressed in motion the order waits for the ship to stop, and flying on takes it back.
spot.land(pilot)
spot.heard(pilot, "stops first")
assert(spot.panel(pilot).waits, "and the panel shows it")
t.hold_direction(pilot)
t.hold_direction(pilot, "south")
t.run_seconds(0.5)
t.hold_direction(pilot)
assert(not spot.panel(pilot).waits)
t.run_seconds(6)
assert(warnings() == 0, "nothing comes down")
-- Its own berth is a pad too, and the one above it.
for _, y in { 14, 23 } do
    spot.fly_to(pilot, y)
    t.messages(pilot)
    assert(spot.below(pilot) == "pad", "the panel says so before the button is pressed")
    spot.land(pilot)
    spot.heard(pilot, "That is a landing pad")
end
t.run_seconds(3)
assert(warnings() == 0, "and nobody is warned")

-- Nor on the courier's pad while the courier is away, nor on the covered way.
local clerk, flier = yard.aloft()
local function courier(): any
    local last: any = nil
    for _, row in spot.rows("region_moved") do
        last = if row.placement == "arrivals" then row else last
    end
    return last
end
local function call_courier(): ()
    t.click(clerk, 11, 29, assert(t.target_at(clerk, 11, 29, "berth_console")))
end
yard.fly_to(flier, 21, yard.Y)
-- The covered way runs under the whole of the stern, and the bow points south.
local site, side = spot.below(flier)
assert(site == "roof" and side == "stern", `{site} {side}`)
local red: { Area } = spot.panel(flier).blocked
assert(#red > 0, "the blocked tiles are shown")
for _, area in red do
    assert(area.y >= bench.SKY_Y + 8 and area.y + area.height <= bench.SKY_Y + 13, `row {area.y} of the stern`)
end
spot.land(flier)
spot.heard(flier, "there is a building below")
call_courier()
t.run_seconds(30)
assert(courier().target_site == "terminal_a", tostring(courier().target_site))
yard.fly_to(flier, 10, 36)
local quiet = warnings()
spot.land(flier)
spot.heard(flier, "That is a landing pad")
t.run_seconds(3)
assert(warnings() == quiet, "nobody is warned of it")
call_courier()
t.run_seconds(35)
assert(courier().target_site == "apron_a", "the courier has its pad")
assert(#spot.rows("region_move_refused") == 0)

-- The ground is looked at in two halves, each in a step of its own. At rest "Set down"
-- waits for both. A pilot who flies on between them has not landed.
local _, hasty = spot.aloft()
for gap = 0, 1 do
    ui_controls.press(hasty, "/act/land")
    t.run_ticks(gap)
    local held = spot.panel(hasty)
    assert(held.waits and held.site == nil, `{gap}: the order waits for the ground, {held.site}`)
    t.hold_direction(hasty, if gap == 0 then "north" else "south")
    t.run_seconds(0.3)
    t.hold_direction(hasty)
    t.run_seconds(4)
    assert(spot.below(hasty) == "free" and not spot.panel(hasty).waits, `{gap}: {spot.below(hasty)}`)
end
assert(#spot.rows("region_moved") == 1, "none of them came down")

-- The helm stops a ship on the outermost row, where nothing can land.
local _, far = spot.aloft()
t.hold_direction(far, "south")
t.run_seconds(8)
t.hold_direction(far)
t.run_seconds(3)
local reached, end_of_it = spot.below(far)
assert(reached == "edge" and end_of_it == "stern", `{reached} {end_of_it}`)
spot.land(far)
spot.heard(far, "beyond the charted ground")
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
    local watcher = t.join()
    bench.stand(watcher, 11, 42)
    t.received(watcher)
    t.run_seconds(timings.LANDING_WARNING_SECONDS - 2)
    spot.heard(hand, case.words)
    assert(#spot.rows("region_moved") == 1, case.name .. ": it does not come down")
    local shown, stands = 0, 0
    for _, frame in t.received(watcher) :: any do
        local text = if frame.kind == "VisualEmitEvent" then frame.value.layers[1].Text else nil
        if text then
            shown, stands = shown + 1, text.duration_ms
        end
    end
    assert(shown > 1 and stands == 0, `{shown} texts, the last for {stands} ms: the time goes with the ship`)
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

-- What people have laid in the open is told before anybody is warned.
for _, preset in { "floor", "wall" } do
    local _, hand = spot.aloft()
    spot.fly_to(hand, spot.Y)
    assert(t.set_composition(3, 44, preset, 0))
    -- Any move, and the ground is looked at anew.
    t.hold_direction(hand, "north")
    t.run_seconds(0.3)
    t.hold_direction(hand)
    t.run_seconds(3)
    local found, where = spot.below(hand)
    assert(found == "built" and where == "port", `{preset}: {found} {where}`)
    spot.land(hand)
    spot.heard(hand, "walls or floors below")
    t.run_seconds(4)
    assert(warnings() == 0 and #spot.rows("region_move_refused") == 0, "and nothing is ordered")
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
