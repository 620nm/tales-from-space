-- Worker NPC example: a possessable service_worker uses held
-- station.engineering access to pass a powered engineering airlock, picks
-- up a wrench, routes to a canister, and uses the wrench on it.
local access_bench = require("@helpers/access_bench")

local structures = table.concat({
    access_bench.spawn("assistant", 1),
    access_bench.leaf(5, "airlock.engineering"),
    "(9, 1, \"connector_port\")",
    "(9, 1, \"canister\")",
}, ", ")
local items = "(7, 1, \"wrench\")"
local source = string.gsub(
    access_bench.source("npc worker bench", structures, items),
    "items: %[",
    "mobs: [(3, 1, \"service_worker\")],\n        items: ["
)
source = string.gsub(
    source,
    "conduits: %[",
    "conduits: [\n            (x: 8, y: 1, conduit: \"pipe\", channel: \"l3\", kind: \"standard\", facing: 15),"
)
t.world(source, 0)
local _watcher = t.join("assistant")
t.run_seconds(12)

local door_opened = #t.ledger_rows("door_opened") > 0
assert(door_opened, "service_worker should open the powered engineering airlock")
local picked = t.items_at(7, 1)
assert(#picked == 0, "service_worker should pick up the wrench from (7, 1)")
local targeted = t.ledger_rows("targeted")
assert(#targeted > 0, "service_worker should target wrench/canister through sense")
assert(
    t.ledger_has("StructureStep", "canister", "displaced"),
    "service_worker should use the wrench to unfasten the canister"
)
