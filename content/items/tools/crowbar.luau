local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")

local CROWBAR_REQUEST_ID = "lunatic/tfs:crowbar"

type UseResult = boolean | { replaced: boolean }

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
    local function pryable(subject: Handle, at: TileAddress): boolean
        -- A wide leaf can be clicked on any cell. The original handle must
        -- still own that exact cell when the wait ends.
        local door = sim.door.at(at)
        return door ~= nil
            and door.subject == subject
            and not door.open
            and not door.moving
            and not door.powered
            and not door.latches.bolted
    end

    local function pry_door(ev: InteractionUsePayload): UseResult
        local actor, tool, at = ev.actor, ev.subject, ev.at
        local claim = ev.claim
        local door = if claim and claim.kind == "door" then claim.entity else nil
        if door == nil or not pryable(door, at) then
            return { replaced = false }
        end

        sim.sound.play({ sound = "crowbar_pry", at = at })
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:items.crowbar.you_jam_the_crowbar_into", {}),
        })
        sim.spawn_task(actor, function()
            -- The wait guards the held tool and reach, and pins the clicked leaf.
            if sim.do_after(actor, 2.5, { target_stationary = true }) == "ok" then
                if sim.custody.holder(tool) ~= actor or not pryable(door, at) then
                    return
                end
                local refused = sim.door.open({
                    subject = door,
                    request_id = CROWBAR_REQUEST_ID,
                    actor = actor,
                    force = true,
                })
                if refused == nil then
                    return -- Only the motor completion can report success.
                end
            end
            sim.message.send({
                recipient = actor,
                message = sim.msg("lunatic/tfs:items.crowbar.you_lose_your_grip_on", {}),
            })
        end)
        return true
    end

    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, pry_door)
end

return content
