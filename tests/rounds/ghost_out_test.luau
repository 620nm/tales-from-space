-- A player without Control may leave a dead body to observe on the
-- `ghost` panel (content/lib/observe.luau): nothing is offered while the
-- body lives, a trip spends one body spawn, a dead prior keeps the player
-- dead, and the per-player cap ends the offers.
local ui_controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "ghost out",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [(1, 1, "player_spawn"), (3, 1, "player_spawn")],
        ),
    ],
)]==],
    7,
    "free_build"
)

local function press(player: number): ()
    ui_controls.press(player, "/action/0")
    t.run_ticks(4)
end

local function plan(player: number): string
    return assert(t.body(player)).plan
end

local crew = t.join()
local witness = t.join()
t.run_seconds(3)
assert(t.ui(crew, "ghost") == nil, "a living player is offered nothing")
assert(t.ui(crew, "observe") == nil, "nor the staff panel")

t.set_health(crew, { oxy = 500 })
t.run_ticks(2)
assert(not assert(t.body(crew)).animate, "the body is dead")
local corpse = t.body_id(crew)
t.run_seconds(3)
assert(t.ui(crew, "ghost") ~= nil, "a dead body is offered the way out")

local spawns = #t.ledger_rows("BodySpawned")
press(crew)
assert(plan(crew) == "observer", "the player observes")
assert(#t.ledger_rows("BodySpawned") == spawns + 1, "one trip spends one body spawn")

t.messages(crew)
t.messages(witness)
t.say(crew, "from beyond")
t.run_ticks(2)
local routes = t.ledger_rows("LineRouted")
assert(routes[#routes] and routes[#routes].channel == "Dead", "the dead prior keeps the player dead")

t.run_seconds(3)
assert(plan(crew) == "observer", "the sweep leaves a ghost trip alone")

press(crew)
assert(plan(crew) == "observer", "a dead body takes nobody back")
assert(t.body_id(crew) ~= corpse, "the corpse stays where it lies")

-- The mode's respawn ends the trip; a second death is the second trip.
local function respawn_and_die(player: number): ()
    t.respawn(player)
    t.run_seconds(3)
    assert(assert(t.body(player)).animate, "respawned alive")
    assert(t.ui(player, "ghost") == nil, "the panel closed with the trip")
    t.set_health(player, { oxy = 500 })
    t.run_ticks(2)
    t.run_seconds(3)
end
respawn_and_die(crew)
assert(t.ui(crew, "ghost") ~= nil, "the second trip is offered")
press(crew)
assert(plan(crew) == "observer", "second trip")
respawn_and_die(crew)
assert(t.ui(crew, "ghost") == nil, "two trips spent: no third offer")

assert(#t.ledger_rows("ScriptEffectRefused") == 0, "no effect was refused")
assert(#t.script_errors() == 0, "no handler raised")
