local illness_actions = require("@helpers/illness_actions")

local SEED = 0
local COLD = 0
local SYMPTOM_WAIT_SECONDS = 900
local SYMPTOM_CHUNK_SECONDS = 10

-- One leg of the former rhinovirus ward spec, on its own fresh world
-- (P15.28): a standing infection progresses to stage 2 and shows the
-- public sneeze and cough. The course is dice: about a quarter of
-- streams cure before all three can be seen, and a cure grants
-- resistance, so the donor cannot be retried. This spec therefore
-- inoculates donors one at a time until one donor is seen at stage 2
-- sneezing and coughing; each donor gets a full observation window,
-- and symptoms are attributed by the donor's name. Keep the jobs'
-- default breath masks: a masked donor cannot spread this by air,
-- so the only infections here are the injections.
t.world(
    [==[(
    name: "rhinovirus progression",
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
                (3, 1, "player_spawn", { "jobs": "medic" }),
                (2, 1, "player_spawn", { "jobs": "engineer" }),
                (4, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 2, "player_spawn", { "jobs": "captain" }),
            ],
            items: [
                (2, 2, "syringe"),
                (2, 2, "syringe"),
                (2, 2, "syringe"),
                (4, 2, "bottle.rhinovirus_culture"),
                (4, 2, "health_analyzer"),
                (4, 2, "health_analyzer"),
                (4, 2, "health_analyzer"),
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
local donors = { t.join("engineer"), t.join("assistant"), t.join("captain") }
t.run_ticks(3)
t.run_seconds(3)

local function body_illness(player: number): boolean
    return illness_actions.has_illness(t.body_target(player, player), COLD)
end

local says = illness_actions.says

local function donor_name(donor: number): string
    local x, y = t.pos(donor)
    local name: string? = nil
    for _, body in ipairs(t.bodies_at(x, y)) do
        if body.player then
            assert(name == nil, "exactly one player stands on the donor's tile")
            name = body.name
        end
    end
    return assert(name, "the donor's name is observable at its tile")
end

local culture = assert(t.target_at(medic, 4, 2, "bottle.rhinovirus_culture"), "the culture bottle is visible")
local shown = false
local report = ""

for _, donor in ipairs(donors) do
    if shown then
        break
    end
    assert(not body_illness(donor), "each donor starts without rhinovirus")
    assert(assert(t.body(donor)).posture == "standing", "the donor is standing when inoculated")
    -- A fresh syringe and analyzer per donor, from the tray stacks.
    illness_actions.take(medic, 2, 2, "syringe")
    illness_actions.draw_from_vessel(medic, 4, 2, culture)
    illness_actions.set_syringe(medic, "inject")
    illness_actions.inject_into_body(medic, donor)
    assert(body_illness(donor), "the culture injection infects the donor")

    illness_actions.take(medic, 4, 2, "health_analyzer")
    local name = donor_name(donor)
    local saw_stage_two = false
    local saw_sneeze = false
    local saw_cough = false
    t.messages(medic)
    for _ = 1, SYMPTOM_WAIT_SECONDS / SYMPTOM_CHUNK_SECONDS do
        t.run_seconds(SYMPTOM_CHUNK_SECONDS)
        illness_actions.body_scan(medic, donor)
        local messages = t.messages(medic)
        if says(messages, "Stage: 2/3.") then
            saw_stage_two = true
        end
        if says(messages, name .. " sneezes.") then
            saw_sneeze = true
        end
        if says(messages, name .. " coughs!") then
            saw_cough = true
        end
        if saw_stage_two and saw_sneeze and saw_cough then
            assert(body_illness(donor), "the donor remains infected when the signs are seen")
            assert(
                assert(t.body(donor)).posture == "standing",
                "the donor is standing when the signs are seen"
            )
            shown = true
            break
        end
        if not body_illness(donor) then
            -- Cured before every sign could be seen; resistance bars a
            -- retry on this donor, so the next donor gets the window.
            break
        end
    end
    report = report
        .. name
        .. ": stage2="
        .. tostring(saw_stage_two)
        .. " sneeze="
        .. tostring(saw_sneeze)
        .. " cough="
        .. tostring(saw_cough)
        .. "; "
end

assert(shown, "a standing infection progresses to stage 2 with a sneeze and a cough (" .. report .. ")")
assert(not body_illness(medic), "the medic stays clear: every donor keeps its breath mask")
