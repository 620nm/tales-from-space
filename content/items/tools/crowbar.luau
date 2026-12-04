local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")

-- The classic, both jobs: pry a floor tile off its plating (instant,
-- tile refunded — the subfloor shows), and force open a dead airlock
-- (powered doors are handled at the receiver step by `fixtures/airlock.luau`,
-- while dead doors fall through here). A forced open asks no access question,
-- and the engine refuses it while a holding latch is on; the bolt pre-check
-- below is this tool's, as tg's try_to_crowbar refuses bolts itself.
local content = {
    id = "crowbar",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.crowbar.name",
    name = "crowbar",
    sprite = "crowbar",
    -- Two names because tg draws held items from PAIRED lefthand /
    -- righthand icon files: one per hand slot, in slot order.
    inhand_sprite = { "held_crowbar_l", "held_crowbar_r" },
    stowed_sprite = "belt_crowbar",
    -- Handling, not use: `crowbar`/`crowbar_pry` above are the noises it
    -- makes DOING something. tg crowbar.dm:19-20.
    pickup_sound = "crowbar_pickup",
    drop_sound = "crowbar_drop",
    -- The equipment class targets dispatch on; no tank, nothing to burn.
    tool = "crowbar",
}

content.actions = {
    action_rules.primary("pry_floor", action_rules.deck("floor_tiles", "grid_cover", "glass_floor",
        "reinforced_glass_floor", "lead_glass_floor", "reinforced_lead_glass_floor")),
    action_rules.primary("pry_door", {
        all = {
            action_rules.kind("door"),
            action_rules.fact("target.door_open", false),
            action_rules.fact("target.door_powered", false),
        },
    }),
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local _self, user, x, y, choice = ev.subject, ev.actor, ev.at.x, ev.at.y, ev.choice
        local _clicked, target = ev.claim, ev.claim
        local _x, _y, _choice = x, y, choice
        -- The server appends the validated clicked atom after the
        -- legacy choice slot. nil is turf; a door record means this
        -- exact authoritative door was named, never rediscovered from
        -- an otherwise target-less tile click.
        local door: DoorState? = nil
        if target ~= nil and target.kind == "door" then
            door = sim.door.at(x, y)
        end
        if door == nil or door.open or door.powered or door.latches.bolted then
            return { replaced = false }
        end
        -- The sustained heave: tg's `operating_sound`, played while
        -- forcing something open (crowbar_prying.ogg).
        sim.sound.play({ sound = "crowbar_pry", at = ev.at })
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.crowbar.you_jam_the_crowbar_into", {}),
        })
        sim.spawn_task(user, function()
            if sim.do_after(user, 2.5, {}) == "ok" then
                local d = sim.door.at(x, y)
                if d ~= nil and not d.open and not d.powered and not d.latches.bolted then
                    local refused = sim.door.open({
                        subject = d.subject,
                        request_id = "lunatic/tfs:crowbar",
                        force = true,
                    })
                    if refused == nil then
                        sim.message.send({
                            recipient = user,
                            message = sim.msg("lunatic/tfs:items.crowbar.the_door_gives_way", {}),
                        })
                    end
                end
            else
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.crowbar.you_lose_your_grip_on", {}),
                })
            end
        end)
        return true
    end)
end

return content
