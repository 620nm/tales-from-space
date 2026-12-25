-- Possession suspends an NPC program immediately, leaves no queued
-- controller input behind, and lets the possessing player steer cleanly.

local PEN_MAP = [==[(
    name: "npc possess pen",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "########",
            ],
            structures: [(1, 1, "player_spawn")],
            mobs: [(4, 1, "stalker_devil")],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
)]==]

t.world(PEN_MAP, 0)
local player = t.join("assistant")
t.run_ticks(2)
local npc = assert(t.bodies_at(4, 1)[1], "stalker_devil stands at (4, 1)")
local res = t.staff_action(player, "lunatic/tfs:body_possess", {
    target = npc.id,
    args = { from = tostring(t.body_id(player)) },
})
assert(res.ok, "staff possess should seat player into possessable stalker_devil")
assert(#t.ledger_rows("possessed") == 1, "possession emits possessed row")

-- With no player input, the suspended program must not move the body.
local px0, py0 = t.pos(player)
t.run_seconds(2)
local px1, py1 = t.pos(player)
assert(px0 == px1 and py0 == py1, "suspended NPC program leaves no queued movement behind")

-- Player controls the possessed body normally.
t.move(player, "east")
t.run_ticks(10)
local px2, _py2 = t.pos(player)
assert(px2 == px1 + 1, "player moves possessed NPC normally")
