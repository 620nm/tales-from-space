local physical_profiles = require("@lib/physical_profiles")
local preserved_organ = require("@lib/medical/preserved_organ")
-- The eyes (docs/BIOLOGY.md §1.2). An organ is an ITEM with an `organ`
-- block: it fits a socket, carries its own pool, and adds its tags to
-- that socket while it is seated. Take it out and the hole it leaves is
-- what every capacity reading its tag sees.
--
-- Pools and decay are STANDARD_ORGAN_THRESHOLD 100 / HEALING 50e-5 /
-- DECAY 111e-5 per second (code/__DEFINES/DNA.dm:137-140)
-- with the thresholds low 10 / high 45
-- (code/modules/surgery/organs/_organ.dm:32-33), unless this file says
-- otherwise below.
--
-- maxHealth 50, low_threshold 20, high_threshold 30
-- (code/modules/surgery/organs/internal/eyes/_eyes.dm:12-14): eyes are
-- smaller and fail sooner than anything else in the head.
local content = {
    id = "organ_eyes",
    category = "anatomy/organs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.organ_eyes.name",
    name = "eyes",
    sprite = "organ_eyes",
    organ = {
        conditions = preserved_organ.conditions,
        slot = "eyes",
        max_health = 50,
        low = 20,
        high = 30,
        heal_per_s = 0.0005,
        decay_per_s = 0.00111,
        tags = { "eye" },
    },
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    local function on_threshold_done(ev: BodyThresholdDonePayload): ()
        local body, edge = ev.body, ev.edge
        local snap = sim.body.read(body)
        if snap == nil or snap.animate ~= true then
            return
        end
        if edge == "high" then
            sim.message.send({
                recipient = body,
                message = sim.msg(
                    "lunatic/tfs:items.organ_eyes.your_vision_blurs_and_swims",
                    {}
                ),
            })
        elseif edge == "fail" then
            sim.message.send({
                recipient = body,
                message = sim.msg("lunatic/tfs:items.organ_eyes.everything_goes_dark", {}),
            })
        end
    end
    script_definition:handle(
        "body.threshold.done",
        { kind = "react", route = "threshold" },
        on_threshold_done
    )
end

return content
