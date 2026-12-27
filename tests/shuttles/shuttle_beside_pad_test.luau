-- The liner is at its pad. The courier comes down in the open against that pad,
-- wall to wall, and both leave in one tick.
local eva = require("@helpers/eva")
local pair = require("@helpers/shuttle_pair")
local timings = t.content_module("shuttles/timings") :: any
-- The pad's northernmost row, where the liner's engines are.
local PAD_NORTH = 31

local caller, pilots = pair.aloft({ "a" })
local passenger, bystander = t.join(), t.join()
eva.suit_up({ passenger, bystander })
pair.stand(passenger, 30, 39)
pair.stand(bystander, 36, 34)
pair.fly_to(pilots.a, "a", { x = 34, y = 26 })
pair.land(pilots.a)
pair.heard(pilots.a, "That is a landing pad")
pair.fly_to(pilots.a, "a", { x = 34, y = 25 })
pair.land(pilots.a)
t.run_seconds(timings.LANDING_SECONDS + 4)
local down = pair.moves("a")[#pair.moves("a")]
assert(down.target_tile and down.target_tile.y + 10 == PAD_NORTH - 1, "the courier's stern is against the pad")

local flown = #pair.moves("a")
assert(#pair.moves("b") == 0, "the liner has not moved")
local other = t.join()
pair.stand(caller, 11, 28)
pair.stand(other, 29, 45)
t.click(caller, 11, 29, assert(t.target_at(caller, 11, 29, "berth_console")))
t.click(other, 29, 44, assert(t.target_at(other, 29, 44, "berth_console")))
t.run_seconds(timings.IGNITION_SECONDS + 0.5)
local first, second = pair.moves("a")[flown + 1], pair.moves("b")[1]
assert(first and second and first.tick == second.tick, "both leave in one tick")
t.run_seconds(timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS + 2)
assert(#pair.moves("a") == flown + 2 and #pair.moves("b") == 2, "and both land")
for _, player in { passenger, bystander } do
    assert(assert(t.body(player)).animate, "nobody is hurt")
end
assert(#pair.rows("lunatic/tfs:crushed") == 0 and #pair.rows("lunatic/tfs:overboard") == 0)
pair.clean()
