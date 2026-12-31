local action_rules = require("@lib/action_rules")
local catwalk_floor = require("@lib/catwalk_floor")
local physical_profiles = require("@lib/physical_profiles")

-- Screws an assembly together, or toggles a catwalk floor cover between closed
-- and open (tg catwalk_plating.dm:37-54), preserving runtime paint color.
local content = {
    id = "screwdriver",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.screwdriver.name",
    name = "screwdriver",
    sprite = "screwdriver",
    inhand_sprite = { "held_screwdriver_l", "held_screwdriver_r" },
    -- What it looks like riding a belt that shows its contents.
    stowed_sprite = "belt_screwdriver",
    -- tg screwdriver.dm:30-31.
    pickup_sound = "screwdriver_pickup",
    drop_sound = "screwdriver_drop",
    tool = "screwdriver",
    actions = {
        action_rules.primary("open_catwalk_cover", catwalk_floor.closed_selector()),
        action_rules.primary("close_catwalk_cover", catwalk_floor.open_selector()),
    },
}

if sim ~= nil then
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    behavior:handle("interaction.use", { kind = "replace", route = "use" }, function(ev: InteractionUsePayload)
        local claim = ev.claim
        if claim ~= nil and claim.kind ~= "component" and claim.kind ~= "turf" then
            return { replaced = false }
        end
        local matched: TileComponentInfo? = nil
        local toggled: string? = nil
        local opening = false
        for _, row in sim.components_at(ev.at) do
            local next_comp, is_opening = catwalk_floor.toggle_of(row.component)
            if next_comp ~= nil then
                if claim == nil or claim.kind ~= "component" or row.instance == claim.instance then
                    matched = row
                    toggled = next_comp
                    opening = is_opening
                    break
                end
            end
        end
        if matched == nil or toggled == nil then
            return { replaced = false }
        end
        sim.composition.place({
            at = ev.at,
            component = toggled,
            replace = { matched.component },
            color = matched.color,
        })
        sim.sound.play({ sound = "screwdriver_use", at = ev.at })
        sim.message.send({
            recipient = ev.actor,
            message = sim.msg(
                if opening
                    then "lunatic/tfs:items.screwdriver.catwalk_cover_removed"
                    else "lunatic/tfs:items.screwdriver.catwalk_cover_added",
                {}
            ),
        })
        return true
    end)
end

return content
