local illness_actions = require("@helpers/illness_actions")

local SEED = 0
local COLD = 0
local WAIT_LIMIT_SECONDS = 240

-- One leg of the former rhinovirus ward spec, on its own fresh world
-- (P15.28): lying rest clears an active infection, the analyzer
-- confirms the cure, and the cured body resists reinoculation from
-- the same culture.
t.world(
    [==[(
    name: "rhinovirus cure",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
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
            structures: [
                (2, 1, "player_spawn", { "jobs": "medic" }),
            ],
            items: [
                (2, 2, "syringe"),
                (3, 2, "bottle.rhinovirus_culture"),
                (1, 2, "health_analyzer"),
                (3, 1, "syringe"),
                (1, 1, "health_analyzer"),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    SEED
)

local medic = t.join("medic")
t.run_ticks(3)
t.run_seconds(3)

local function body_illness(player: number): boolean
    return illness_actions.has_illness(t.body_target(player, player), COLD)
end

local says = illness_actions.says

assert(not body_illness(medic), "the medic starts without rhinovirus")

local culture = assert(t.target_at(medic, 3, 2, "bottle.rhinovirus_culture"), "the culture bottle is visible")
illness_actions.take(medic, 2, 2, "syringe")
illness_actions.draw_from_vessel(medic, 3, 2, culture)
illness_actions.set_syringe(medic, "inject")
local toxin_before = t.circulation(medic).toxin or 0
illness_actions.inject_into_body(medic, medic)
assert(body_illness(medic), "the self-injection infects the medic")
assert((t.circulation(medic).toxin or 0) <= toxin_before + 1e-9, "untyped culture blood causes no toxin")

-- Lying recovery clears the bloodstream rider and is visible to the analyzer.
illness_actions.take(medic, 1, 2, "health_analyzer")
t.rest(medic, true)
t.run_ticks(2)
assert(assert(t.body(medic)).posture == "lying", "the medic is lying down during the cure leg")
local cured = false
for _ = 1, WAIT_LIMIT_SECONDS do
    t.run_seconds(1)
    if not body_illness(medic) then
        cured = true
        break
    end
end
assert(cured, "lying rest eventually clears the active illness")
t.messages(medic)
illness_actions.self_scan(medic)
assert(says(t.messages(medic), "No pathogens detected."), "the analyzer confirms the cured body is clear")
assert(not body_illness(medic), "the illness rider clears with the cure")
t.rest(medic, false)
t.run_seconds(1)
assert(assert(t.body(medic)).posture == "standing", "the medic gets up before reinoculation")

-- Re-exposure through the same culture is rejected by the acquired
-- resistance. A fresh syringe starts in draw mode.
local reinoculation = illness_actions.take(medic, 3, 1, "syringe")
illness_actions.draw_from_vessel(medic, 3, 2, culture)
assert(
    illness_actions.has_illness(reinoculation, COLD),
    "the reinoculation draw still carries rhinovirus"
)
illness_actions.set_syringe(medic, "inject")
local post_cure_toxin = t.circulation(medic).toxin or 0
illness_actions.inject_into_body(medic, medic)
assert(not body_illness(medic), "the cured medic resists culture reinoculation")
assert((t.circulation(medic).toxin or 0) <= post_cure_toxin + 1e-9, "the resisted exposure has no toxin effect")
illness_actions.take(medic, 1, 1, "health_analyzer")
t.messages(medic)
illness_actions.self_scan(medic)
assert(says(t.messages(medic), "No pathogens detected."), "the analyzer confirms reinoculation stayed clear")
