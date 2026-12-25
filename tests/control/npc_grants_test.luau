-- Denied vs granted NPC capabilities: security_probe declares no grants
-- and is blocked by the opaque wall and locked door, while warden_probe
-- declares sight_through_walls and free_access and records grant usage.
local access_bench = require("@helpers/access_bench")

-- Denied probe: no grants, cannot open locked engineering airlock or see across walls.
local denied_structures = table.concat({
    access_bench.spawn("assistant", 7),
    access_bench.leaf(5, "airlock.engineering"),
}, ", ")
local denied_src = string.gsub(
    access_bench.source("npc grants denied", denied_structures, ""),
    "items: %[",
    "mobs: [(3, 1, \"security_probe\")],\n        items: ["
)
t.world(denied_src, 0)
local _p1 = t.join("assistant")
t.run_seconds(5)
assert(#t.ledger_rows("door_opened") == 0, "security_probe must not open locked engineering airlock")
assert(#t.ledger_rows("controller_grant_used") == 0, "security_probe must not use any grant")
assert(#t.ledger_rows("controller_grant_denied") > 0, "security_probe must ledger denied through-wall sense")

-- Granted probe: sight_through_walls lets it acquire the human behind the wall.
local SEALED_MAP = [==[(
    name: "npc grants allowed",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#...#...#",
                "#...#...#",
                "#########",
            ],
            structures: [(6, 1, "player_spawn")],
            mobs: [(2, 1, "warden_probe")],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]
t.world(SEALED_MAP, 0)
local _p2 = t.join("assistant")
t.run_seconds(3)
assert(#t.ledger_rows("controller_grant_used") > 0, "warden_probe must ledger used sight_through_walls grant")
assert(#t.ledger_rows("targeted") > 0, "warden_probe must acquire target through wall")

-- Granted free_access: warden_probe opens a locked engineering airlock without held access,
-- and possession strips its grants so no further grant usage occurs.
local granted_structures = table.concat({
    access_bench.spawn("assistant", 7),
    access_bench.leaf(5, "airlock.engineering"),
}, ", ")
local granted_src = string.gsub(
    access_bench.source("npc grants free access", granted_structures, ""),
    "items: %[",
    "mobs: [(3, 1, \"warden_probe\")],\n        items: ["
)
t.world(granted_src, 0)
local p3 = t.join("assistant")
t.run_seconds(6)
assert(#t.ledger_rows("door_opened") > 0, "warden_probe must open locked engineering airlock via free_access")
local used_before = #t.ledger_rows("controller_grant_used")
assert(used_before > 0, "warden_probe must ledger used free_access grant")

local probe_target: number? = nil
for x = 1, 14 do
    for _, body in t.bodies_at(x, 1) do
        if body.id ~= t.body_id(p3) then
            probe_target = body.id
            break
        end
    end
    if probe_target ~= nil then
        break
    end
end
assert(probe_target ~= nil, "warden_probe body exists")
local res = t.staff_action(p3, "lunatic/tfs:body_possess", {
    target = probe_target,
    args = { from = tostring(t.body_id(p3)) },
})
assert(res.ok, "player can possess warden_probe")
t.run_seconds(2)
assert(
    #t.ledger_rows("controller_grant_used") == used_before,
    "possessing warden_probe must suspend grants"
)
