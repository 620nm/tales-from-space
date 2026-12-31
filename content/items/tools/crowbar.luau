local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local catwalk_floor = require("@lib/catwalk_floor")
local door_pry = require("@lib/access/door_pry")
local ui_label = require("@lib/ui_label")

type UseResult = boolean | { replaced: boolean }

-- Pry a floor tile off its plating or force an unpowered door.
-- Powered doors answer at the receiver. The tool checks bolts before
-- the wait and the motor still enforces holding latches at the end.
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

local pry_closed_catwalk = action_rules.primary("pry_catwalk_closed", catwalk_floor.closed_selector())
pry_closed_catwalk.label = "lunatic/tfs:ui.affordance.pry_floor"
pry_closed_catwalk.refuse = {
    {
        when = true,
        label = ui_label.pack("lunatic/tfs:items.crowbar.remove_cover_first"),
    },
}

content.actions = {
    action_rules.primary("pry_floor", action_rules.deck(
        "floor_tiles", "nonslip_floor", "glass_floor",
        "reinforced_glass_floor", "lead_glass_floor", "reinforced_lead_glass_floor")),
    action_rules.primary("pry_floor", action_rules.deck(
        "catwalk_floor_iron_open", "catwalk_floor_smooth_iron_open",
        "catwalk_floor_maintenance_open", "catwalk_floor_titanium_open")),
    pry_closed_catwalk,
    action_rules.primary("pry_floor", action_rules.deck(
        "textured_floor", "textured_floor_large", "textured_floor_half_h",
        "textured_floor_half_v", "textured_floor_edge_s", "textured_floor_edge_n")),
    action_rules.primary("pry_floor", action_rules.deck(
        "textured_floor_edge_e", "textured_floor_edge_w", "textured_floor_corner_se",
        "textured_floor_corner_nw", "textured_floor_corner_ne", "textured_floor_corner_sw")),
    action_rules.primary("pry_floor", action_rules.deck(
        "floor_tiles_large", "floor_tiles_half_h", "floor_tiles_half_v",
        "floor_tiles_edge_s", "floor_tiles_edge_n")),
    action_rules.primary("pry_floor", action_rules.deck(
        "floor_tiles_edge_e", "floor_tiles_edge_w", "floor_tiles_corner_se",
        "floor_tiles_corner_nw", "floor_tiles_corner_ne", "floor_tiles_corner_sw")),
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
    local function pryable_state(door: DoorState?, subject: Handle): boolean
        return door ~= nil
            and door.subject == subject
            and not door.open
            and not door.moving
            and not door.powered
            and not door.latches.bolted
    end

    local function pryable(
        subject: Handle,
        at: TileAddress,
        face: CardinalDirection?
    ): boolean
        -- A wide leaf can be clicked on any cell; a face door is queried on
        -- the claimed leaf's exact side. Both reads must name that claim.
        local door = sim.door.at(at)
        if pryable_state(door, subject) then
            return true
        end
        if face ~= nil then
            return pryable_state(sim.door.on_face(at, face), subject)
        end
        return false
    end

    -- The side of its tile a face door stands on.
    local function face_of(door: Handle): CardinalDirection?
        local facing = door.facing
        return if facing == "north" or facing == "east" or facing == "south" or facing == "west"
            then facing
            else nil
    end

    local function pry_door(ev: InteractionUsePayload): UseResult
        local actor, tool, at = ev.actor, ev.subject, ev.at
        local claim = ev.claim
        if claim == nil or claim.kind == "turf" or claim.kind == "component" then
            for _, row in sim.components_at(at) do
                if catwalk_floor.is_closed(row.component)
                    and (claim == nil or claim.kind ~= "component" or row.instance == claim.instance)
                then
                    sim.message.send({
                        recipient = actor,
                        message = sim.msg("lunatic/tfs:items.crowbar.remove_cover_first", {}),
                    })
                    return true
                end
            end
        end
        local door = if claim and claim.kind == "door" then claim.entity else nil
        if door == nil then
            return { replaced = false }
        end
        if not pryable(door, at, face_of(door)) then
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
                -- A ship may have carried the leaf elsewhere and turned it.
                local now = door.tile
                if sim.custody.holder(tool) ~= actor or now == nil or not pryable(door, now, face_of(door)) then
                    return
                end
                local refused = sim.door.open({
                    subject = door,
                    request_id = door_pry.REQUEST_ID,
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
