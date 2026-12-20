local illness_actions = require("@helpers/illness_actions")

local SEED = 0
local COLD = 0

-- One leg of the former rhinovirus ward spec, on its own fresh world
-- (P15.28): the culture bottle's untyped blood carries The Cold through
-- a real syringe draw into a patient's bloodstream, with no
-- compatibility toxin because untyped blood cannot react.
t.world(
    [==[(
    name: "rhinovirus infection",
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
                (3, 1, "player_spawn", { "jobs": "engineer" }),
            ],
            items: [
                (2, 2, "syringe"),
                (3, 2, "bottle.rhinovirus_culture"),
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
local donor = t.join("engineer")
t.run_ticks(3)
t.run_seconds(3)

local function body_illness(player: number): boolean
    return illness_actions.has_illness(t.body_target(player, player), COLD)
end

assert(not body_illness(medic) and not body_illness(donor), "both patients start without rhinovirus")

-- The culture starts with blood and a rhinovirus rider, but no blood type.
local culture = assert(t.target_at(medic, 3, 2, "bottle.rhinovirus_culture"), "the culture bottle is visible")
assert((assert(t.contents(culture)).blood or 0) > 0, "the culture bottle contains blood")
assert(illness_actions.has_illness(culture, COLD), "the culture bottle carries The Cold")
assert(not illness_actions.has_rider(culture, "blood_identity"), "the culture blood is intentionally untyped")

local syringe = illness_actions.take(medic, 2, 2, "syringe")
illness_actions.draw_from_vessel(medic, 3, 2, culture)
assert(illness_actions.has_illness(syringe, COLD), "a real draw carries rhinovirus into the syringe")
assert(not illness_actions.has_rider(syringe, "blood_identity"), "the culture draw remains untyped")

illness_actions.set_syringe(medic, "inject")
local donor_toxin = t.circulation(donor).toxin or 0
illness_actions.inject_into_body(medic, donor)
assert(body_illness(donor), "the culture injection infects the engineer")
assert((t.circulation(donor).toxin or 0) <= donor_toxin + 1e-9, "untyped culture blood causes no compatibility toxin")
assert(
    not illness_actions.has_rider(culture, "blood_identity"),
    "drawing from the culture does not type its remaining blood"
)
assert(not body_illness(medic), "handling the syringe does not infect the medic")
