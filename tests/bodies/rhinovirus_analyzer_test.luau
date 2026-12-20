local illness_actions = require("@helpers/illness_actions")

local SEED = 0
local COLD = 0
local BODY_REPORT = "Warning: Virus detected. Name: The Cold. Type: Airborne. Stage: 1/3. Cure: Rest."
local VESSEL_REPORT =
    "Warning: Virus detected. Name: The Cold. Type: Airborne. Stage: Carried in fluid. Host cure: Rest."

-- One leg of the former rhinovirus ward spec, on its own fresh world
-- (P15.28): the health analyzer reports The Cold in an infected body
-- and in a carried specimen, and each report is private to the scanner.
t.world(
    [==[(
    name: "rhinovirus analyzer",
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
                (4, 1, "player_spawn", { "jobs": "assistant" }),
            ],
            items: [
                (2, 2, "syringe"),
                (3, 2, "bottle.rhinovirus_culture"),
                (2, 2, "bottle.rhinovirus_culture"),
                (2, 1, "health_analyzer"),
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
local bystander = t.join("assistant")
t.run_ticks(3)
t.run_seconds(3)

local function body_illness(player: number): boolean
    return illness_actions.has_illness(t.body_target(player, player), COLD)
end

local says = illness_actions.says

assert(not body_illness(donor), "the donor starts without rhinovirus")

-- Infect the donor through the real culture draw and injection.
local culture = assert(t.target_at(medic, 3, 2, "bottle.rhinovirus_culture"), "the culture bottle is visible")
illness_actions.take(medic, 2, 2, "syringe")
illness_actions.draw_from_vessel(medic, 3, 2, culture)
illness_actions.set_syringe(medic, "inject")
illness_actions.inject_into_body(medic, donor)
assert(body_illness(donor), "the culture injection infects the engineer")

illness_actions.take(medic, 2, 1, "health_analyzer")

t.messages(medic)
t.messages(donor)
t.messages(bystander)
illness_actions.body_scan(medic, donor)
assert(says(t.messages(medic), BODY_REPORT), "the analyzer reports The Cold at stage 1/3")
assert(not says(t.messages(donor), BODY_REPORT), "the body report is private to the scanner")
assert(not says(t.messages(bystander), BODY_REPORT), "a bystander does not receive the body report")
assert(body_illness(donor), "the analyzer observation agrees with the bloodstream rider")

local specimen = assert(
    t.target_at(medic, 2, 2, "bottle.rhinovirus_culture"),
    "a second culture bottle is visible"
)
t.messages(medic)
t.messages(donor)
t.messages(bystander)
illness_actions.item_scan(medic, 2, 2, specimen)
assert(says(t.messages(medic), VESSEL_REPORT), "the analyzer reports rhinovirus in an accessible vessel")
assert(not says(t.messages(donor), VESSEL_REPORT), "the nearby donor does not receive the vessel report")
assert(not says(t.messages(bystander), VESSEL_REPORT), "the vessel report is private to the scanner")
