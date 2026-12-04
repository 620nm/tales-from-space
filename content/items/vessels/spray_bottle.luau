local action_rules = require("@lib/action_rules")
local physical_profiles = require("@lib/physical_profiles")

local SPRAY, STREAM = 0, 1
local content = {
    id = "spray_bottle",
    entity_class = "carried",
    visual_layer = "item",
    name_label = "lunatic/tfs:entity.spray_bottle.name",
    name = "spray bottle",
    sprite = "spray_bottle",
    -- What it draws stowed in a janitor's trolley (janitor.dm:367-368).
    stowed_sprite = "janitor_trolley_spray",
    volume_ml = 250,
    modes = 2,
    mode = SPRAY,
    acts_on_items = true,
    gestures = { "middle" },
    -- Ordinary loose items use the pack's 1 kg physical scale.
    motion_response = physical_profiles.loose_item1kg,
    variants = {
        -- tg's `spray/cleaner` (spray.dm:184-189): 100 u of cleaner at 1 mL a
        -- unit, 110 g/mol. tg's smaller bottle and two-unit nozzle stay out:
        -- a variant keeps its base's vessel.
        cleaner = {
            name_label = "lunatic/tfs:entity.spray_bottle.cleaner.name",
            name = "space cleaner",
            contents = { space_cleaner = 0.91 },
        },
    },
    ranged_use = {
        visual_layer = "effects",
        -- tg chemspray pass_flags = PASSTABLE | PASSGRILLE (chemspray.dm:5).
        crossing = "spray",
        range = 5,
        -- tg spray.dm:78 CLICK_CD_RANGE * 2: the claim window and the
        -- least wait between parcel launches.
        cooldown_seconds = 0.8,
        launch_interval_seconds = 0.8,
        effect = "spray_puff",
        sound = "spray",
        recoil_per_kg = 100,
    },
}
content.actions = { action_rules.primary("spray", true) }
table.insert(content.actions, action_rules.self_use("set_spray_mode"))

if sim ~= nil then
    local d = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    d:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        local next_mode = (assert(sim.mode.read(ev.subject)).index + 1) % 2
        sim.mode.set({ entity = ev.subject, mode = next_mode })
        sim.message.send({
            recipient = ev.actor,
            message = sim.msg(
                next_mode == STREAM and "lunatic/tfs:items.spray_bottle.stream"
                    or "lunatic/tfs:items.spray_bottle.spray",
                {}
            ),
        })
        return true
    end)
    d:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local target = ev.at
        if ev.claim ~= nil and ev.claim.entity ~= nil then
            target = ev.claim.entity
        end
        sim.matter.spray({
            from = ev.subject,
            target = target,
            mode = assert(sim.mode.read(ev.subject)).index == STREAM and "stream" or "spray",
        })
        return true
    end)
end
return content
