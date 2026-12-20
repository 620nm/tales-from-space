local action_rules = require("@lib/action_rules")
local physical_profiles = require("@lib/physical_profiles")

local SPRAY, STREAM = 0, 1
-- tg 50 u through the 0.025 mol/u bridge (spray.dm:52-60).
local REFILL_MOL = 1.25
local content = {
    id = "spray_bottle",
    category = "cleaning",
    entity_class = "carried",
    visual_layer = "item",
    name_label = "lunatic/tfs:entity.spray_bottle.name",
    name = "spray bottle",
    sprite = "spray_bottle",
    -- What it draws stowed in a janitor's trolley (janitor.dm:367-368).
    stowed_sprite = "janitor_trolley_spray",
    volume_ml = 250,
    -- What a machine's dock takes (lib/dock.luau).
    hint_tags = { "vessel" },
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
        -- tg spray.dm:78 CLICK_CD_RANGE * 2: the claim window.
        cooldown_seconds = 0.8,
        effect = "spray_puff",
        sound = "spray",
    },
    matter_launch = {
        range = 5,
        -- tg 5 u through the 0.025 mol/u bridge (spray.dm:14).
        dose = { moles = 0.125, exact = true },
        particles = 1,
        cooldown_seconds = 0.8,
        recoil_per_kg = 100,
        deposit = "per_tile",
        modes = {
            spray = {},
            stream = { range = 1, deposit = "end_only" },
        },
    },
}
content.actions = { action_rules.primary("spray", true) }
content.actions[#content.actions + 1] = action_rules.self_use("set_spray_mode")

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
        local target_entity = if ev.claim ~= nil then ev.claim.entity else nil
        local user_at = ev.actor.tile
        -- Refill from an adjacent unsealed vessel instead of spraying it
        -- (tg spray.dm:52-60); sealed vessels and living bodies are sprayed at.
        if
            target_entity ~= nil
            and target_entity ~= ev.subject
            and sim.body.read(target_entity) == nil
            and user_at ~= nil
            and user_at.instance == ev.at.instance
            and user_at.z == ev.at.z
            and math.max(math.abs(ev.at.x - user_at.x), math.abs(ev.at.y - user_at.y)) <= 1
        then
            local source = sim.matter_read(target_entity)
            if source ~= nil and not source.sealed then
                local condensed = 0
                for _, entry in source.contents do
                    condensed += (entry.liquid or 0) + (entry.solid or 0)
                end
                if condensed > 0 then
                    sim.matter.transfer({
                        from = target_entity,
                        to = ev.subject,
                        amount = REFILL_MOL,
                        phases = { "liquid", "solid" },
                        reason = "refill",
                    })
                end
                return true
            end
        end
        sim.matter.launch({
            from = ev.subject,
            target = ev.at,
            mode = assert(sim.mode.read(ev.subject)).index == STREAM and "stream" or "spray",
            reason = "spray",
        })
        return true
    end)
end
return content
