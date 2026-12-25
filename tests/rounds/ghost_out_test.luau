-- A player without Control may leave a dead body to observe on the
-- `ghost` panel (content/lib/observation/observe.luau): living players may opt into a
-- narrow view, while dead trips keep their cap, corpse and revival policy.
local clock = require("@helpers/clock")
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
    roof: [
        "......",
        "......",
        "......",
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

local function assert_living_offer(player: number): ()
    local panel = ui_controls.record(t.ui(player, "ghost"))
    local data = ui_controls.record(panel.data)
    assert(ui_controls.label_reference(data.note, "pack") == "lunatic/tfs:ghost.living",
        "the living offer replaces the dead trip")
end

local crew = t.join()
local witness = t.join()
t.run_seconds(3)
assert(t.ui(crew, "ghost") ~= nil, "a living player may opt into observation")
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

assert(ui_controls.find(crew, "/action/0") == nil, "a dead body offers no way back")
assert(t.body_id(crew) ~= corpse, "the corpse stays where it lies")

assert(ui_controls.find(crew, "respawn") ~= nil, "but the way to a new one is on the screen")

-- The mode's respawn ends the trip; a second death is the second trip.
local function respawn_and_die(player: number): ()
    t.respawn(player)
    t.run_seconds(3)
    assert(assert(t.body(player)).animate, "respawned alive")
    assert_living_offer(player)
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

-- Revived mid-trip: a defibrillator restarts the corpse's heart, and the
-- sweep pulls the ghost back into the living body; no living player keeps
-- the drift lens.
t.world(
    [==[(
    name: "ghost revived",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "#####", "#...#", "#####" ],
            items: [ (1, 1, "defib") ],
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7,
    "free_build"
)
local medic = t.join()
local patient = t.join()
t.run_ticks(3)
local patient_x, patient_y = t.pos(patient)
local corpse_target = t.body_target(medic, patient)
local revived_corpse = t.body_id(patient)
t.set_health(patient, { brute = 200 })
t.run_ticks(2)
t.set_health(patient, { brute = 0, burn = 0, oxy = 0, tox = 0 })
t.run_ticks(2)
assert(not assert(t.body(patient)).animate, "healed parts, stopped heart: still dead")
t.run_seconds(3)
press(patient)
assert(plan(patient) == "observer", "the dead patient ghosts out")

local defib = assert(t.target_at(medic, 1, 1, "defib"), "the defibrillator lies at 1,1")
t.click(medic, 1, 1, defib)
t.run_ticks(2)
assert(t.hands(medic).held == "defib", "the defibrillator is in hand")
t.click(medic, patient_x, patient_y, assert(t.target_at(medic, patient_x, patient_y, corpse_target)))
t.run_ticks(clock.deadline_ticks(5.0) + 10)
local corpse_alive = false
for _, body in t.bodies_at(patient_x, patient_y) do
    if body.id == revived_corpse then
        corpse_alive = body.animate
    end
end
assert(corpse_alive, "the shock revived the left body")
t.run_seconds(5)
assert(t.body_id(patient) == revived_corpse, "the sweep pulled the ghost back")
local back = assert(t.body(patient))
assert(back.plan == "human" and back.animate, "into the living body, off the observer lens")
assert_living_offer(patient)
assert(#t.script_errors() == 0, "no handler raised")
