-- A drip and a fire aboard both go on through a launch that takes them to
-- another map.
local bench = require("@helpers/shuttle_bench")
local ignition_room = require("@helpers/ignition_room")
local iv_drip = require("@helpers/iv_drip")

local caller = bench.world("b", 9, 13, { own_map = true })
local nurse, patient = t.join(), t.join()
local stand = bench.aboard("structure", "iv_drip", 6, 27)
bench.aboard("item", "blood_pack.o_minus", 7, 28)
bench.stand(nurse, 7, 27)
bench.stand(patient, 6, 28)
local pack = iv_drip.mount(nurse, "blood_pack.o_minus", 7, 28, 6, 27)
iv_drip.attach(nurse, 6, 27, patient)

local function blood(): number
    return assert(t.contents(pack)).blood or 0
end

bench.use(caller, 8, 20, "berth_console")
bench.last_call()
bench.crossing(2)
t.run_seconds(1)
local before = blood()
assert(before > 0, "the pack is not empty yet")
t.run_seconds(4)
assert(t.field(stand, "lunatic/tfs:iv_connected") == true, "the line holds")
assert(blood() < before, "and still runs in flight")
assert(#t.script_errors() == 0)

-- Spirit vapor along the aisle, lit at one end just before the launch. The
-- fire takes two seconds a tile, so it is still spreading when the ship leaves.
local arsonist = bench.world("b", 9, 13, { own_map = true })
local dispatcher = t.join()
bench.stand(dispatcher, 8, 19)
bench.stand(arsonist, 4, 29)
for x = 4, 10 do
    assert(t.foul_room(x, 29, "ethanol", 4))
end
t.give(arsonist, "burner")
bench.use(dispatcher, 8, 20, "berth_console")
bench.last_call()
t.use_self(arsonist)
t.run_ticks(1)
ignition_room.touch(arsonist, 5, 29)
assert(#ignition_room.latch_edges(true) >= 1, "the vapor is lit")
local launch = bench.crossing(2)
-- Through the flight, the landing and a while after.
t.run_seconds(bench.FLIGHT_SECONDS + 20)
assert(#t.ledger_rows("region_moved") == 2, "the ship is down again")
local caught = 0
for _, row in ignition_room.latch_edges(true) do
    caught += if row.seq > launch.seq then 1 else 0
end
assert(caught >= 1, "the fire goes on spreading in flight")
assert(#ignition_room.latch_edges(false) == 0, "and nothing goes out for having moved")
