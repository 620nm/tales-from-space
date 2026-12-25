local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local yard = require("@helpers/shuttle_yard_spot")
local timings = t.content_module("shuttles/timings") :: any

-- Somebody under the ship has the whole warning, and dies if they stay.
local caller, pilot = spot.aloft()
local victim = t.join()
bench.stand(victim, spot.UNDER_X, spot.UNDER_Y)
t.messages(victim)
t.received(pilot)
spot.land(pilot)
spot.heard(pilot, "sets down here")
local warned = spot.until_rows("lunatic/tfs:landing_warned", 1, 5)
assert(tonumber(warned.fields.on_pad) == 1, `one body is under it, not {warned.fields.on_pad}`)
t.run_ticks(4)
spot.heard(victim, "right on top of you")
-- The pilot's outside picture is told the time as soon as the people below are.
local timed = false
for _, frame in t.received(pilot) :: any do
    local msg = if frame.kind == "Camera" then frame.value.msg else nil
    local event = if type(msg) == "table" then msg.Event else nil
    local emit = if type(event) == "table" then event.Emit else nil
    timed = timed or (emit ~= nil and emit.layers[1].Text ~= nil)
end
assert(timed, "the first pulse reaches the outside picture")
local down = spot.until_rows("region_moved", 2, 14)
assert(down.tick - warned.tick == timings.LANDING_WARNING_SECONDS * t.tick_hz(), `{down.tick - warned.tick} ticks of warning`)
t.run_ticks(4)
bench.clean()
t.run_seconds(1)
assert(#spot.rows("session_camera_closed") == 1 and #spot.rows("session_camera_refused") == 0, "the picture ends once")
local crushed = spot.rows("lunatic/tfs:crushed")
assert(#crushed == 1, "the ship comes down on them")
assert(crushed[1].fields.site == "spot_b" and crushed[1].fields.sent_by, "the row names the spot and the pilot")
local tile = down.target_tile
assert(tile.x == spot.X and math.abs(tile.y - spot.Y) <= 1 and tile.z == 0, `{tile.x},{tile.y},{tile.z}`)

-- It lies there with its hatch open and stays, and its berth says where it is.
t.run_seconds(3)
local gate = assert(t.door_at(tile.x, tile.y))
assert(not gate.latches.bolted, "the hatch is free")
local told = bench.read(caller)
assert(string.find(told, "set down away from its berths", 1, true) and string.find(told, "south of the surface berth", 1, true), told)
t.run_seconds(40)
assert(#spot.rows("region_moved") == 2, "it waits until somebody sends it")

-- A call from the berth brings it home, with a berth's takeoff and landing.
bench.use(caller, 8, 20, "berth_console")
t.run_seconds(timings.IGNITION_SECONDS - 0.5)
assert(#spot.rows("region_moved") == 2, "it lights up first")
spot.until_rows("region_moved", 3, 3)
local home = spot.until_rows("region_moved", 4, timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS + 5)
assert(home.target_site == "apron_b", tostring(home.target_site))
bench.clean()

-- A ship that left a berth facing east comes down the way it flies: its hull
-- west of its gate.
local under = bench.world("a", 7, 11, { terminal_faces_east = true })
local turner = t.join()
t.staff_edit({ Move = { target = t.body_id(turner), pos = { x = 10, y = 12, z = 2 } } })
spot.until_rows("region_moved", 1, 12)
t.run_seconds(2)
spot.steer(turner)
spot.fly_to(turner, spot.Y + 4)
assert(spot.pose().heading == 90, `{spot.pose().heading}`)
local gate_x = math.floor(spot.pose().x - bench.SKY_Y - 0.5)
bench.stand(under, gate_x - 6, spot.Y + 6)
spot.land(turner)
local turned = spot.until_rows("region_moved", 2, 14)
assert(turned.target_tile.turns == 1 and turned.target_tile.x == gate_x, `{turned.target_tile.turns} {turned.target_tile.x} {gate_x}`)
t.run_ticks(4)
assert(#spot.rows("lunatic/tfs:crushed") == 1, "it lies where its warning was")
bench.clean()

-- "Set down" in the middle of a glide stops the ship and then brings it down. The
-- panel counts the levels and the seconds.
local _, glider = spot.aloft()
spot.fly_to(glider, spot.Y - 2)
t.hold_direction(glider, "south")
t.run_seconds(0.5)
spot.land(glider)
t.hold_direction(glider)
local seen: { [number]: boolean } = {}
local high = spot.panel(glider).level
assert(high >= 5, `{high} levels up`)
local lowest = high
for _ = 1, 20 * t.tick_hz() do
    if #spot.rows("region_moved") == 2 then
        break
    end
    local view = spot.panel(glider)
    if view.landing_seconds then
        seen[view.landing_seconds] = true
    end
    lowest = math.min(lowest, view.level)
    t.run_ticks(1)
end
assert(#spot.rows("region_moved") == 2, "it lands")
for second = 1, 9 do
    assert(seen[second], `{second} is shown`)
end
assert(lowest <= 0.5, `the height goes down with the ship, to {lowest}`)
bench.clean()

-- In the shipped yard, with the courier at rest on its pad: the dead are the liner's.
local _, flier = yard.aloft()
local bystander = t.join()
yard.stand(bystander, yard.X, yard.Y)
local arrivals = 0
for _, row in spot.rows("region_moved") do
    arrivals += if row.placement == "arrivals" then 1 else 0
end
assert(arrivals % 2 == 0, "the courier is at its pad")
spot.land(flier)
t.run_seconds(12)
local dead = spot.rows("lunatic/tfs:crushed")
assert(#dead == 1 and dead[1].fields.placement == "departures" and dead[1].fields.site == "spot_b", "the liner's dead")
