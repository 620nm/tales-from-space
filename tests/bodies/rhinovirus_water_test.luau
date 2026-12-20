local composition = require("@helpers/composition")
local illness_actions = require("@helpers/illness_actions")

local SEED = 0
local COLD = 0
local VESSEL_REPORT =
    "Warning: Virus detected. Name: The Cold. Type: Airborne. Stage: Carried in fluid. Host cure: Rest."

-- One leg of the former rhinovirus ward spec, on its own fresh world
-- (P15.28): real culture mixed into a water beaker keeps the virus,
-- the analyzer says so privately, and a distinct healthy player who
-- drinks the water-and-blood mixture is infected. The route is
-- deliberately a mixture; it does not claim a blood-free specimen.
t.world(
    [==[(
    name: "rhinovirus water",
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
                (4, 1, "player_spawn", { "jobs": "captain" }),
            ],
            items: [
                (2, 2, "bottle.rhinovirus_culture"),
                (3, 2, "beaker.water"),
                (3, 1, "health_analyzer"),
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
local water_drinker = t.join("captain")
t.run_ticks(3)
t.run_seconds(3)

local function body_illness(player: number): boolean
    return illness_actions.has_illness(t.body_target(player, player), COLD)
end

assert(not body_illness(medic), "the medic starts without rhinovirus")
assert(not body_illness(water_drinker), "the water recipient starts without rhinovirus")

illness_actions.take(medic, 2, 2, "bottle.rhinovirus_culture")
local water = assert(t.target_at(medic, 3, 2, "beaker.water"), "the water beaker is visible")
t.click(medic, 3, 2, water)
t.run_ticks(2)
local mixture = assert(t.contents(water), "the beaker contents are observable")
assert((mixture.water or 0) > 0, "the contaminated vessel still contains water")
assert((mixture.blood or 0) > 0, "the tested vessel honestly contains culture blood too")
assert(illness_actions.has_illness(water, COLD), "the water-and-blood mixture retains rhinovirus")

illness_actions.take(medic, 3, 1, "health_analyzer")
t.messages(medic)
t.messages(water_drinker)
illness_actions.item_scan(medic, 3, 2, water)
assert(
    illness_actions.says(t.messages(medic), VESSEL_REPORT),
    "the analyzer reports rhinovirus in the accessible water mixture"
)
assert(
    not illness_actions.says(t.messages(water_drinker), VESSEL_REPORT),
    "the water specimen report remains private"
)

local function drink_count(): number
    local count = 0
    for _, row in ipairs(t.ledger_rows("matter_moved")) do
        if row.reason == "drink" then
            count += 1
        end
    end
    return count
end

local drank_before = drink_count()
illness_actions.take(water_drinker, 3, 2, "beaker.water")
local drinker_x, drinker_y = t.pos(water_drinker)
composition.click_deck(water_drinker, drinker_x, drinker_y)
t.run_ticks(2)
assert(drink_count() == drank_before + 1, "the player performs one real drink action")
assert(body_illness(water_drinker), "drinking the contaminated water mixture infects a distinct host")
assert(not body_illness(medic), "the medic remains healthy during the water route")
