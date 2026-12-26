local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local area_box = require("@lib/power/area_box")
local device_link = require("@lib/device_link")

-- The rapid part exchange device: a bag you walk a machine's sockets
-- with (tg `code/modules/research/part_replacer.dm:2-26`).
--
-- Click a machine with it and every socket that the bag holds a better
-- component for gets one. What comes out goes back into the bag — that
-- is the engine's own rule for a swap whose part came out of a
-- container (`sim/parts/swap.rs`), and it is tg's: one pass leaves the
-- bag holding as many parts as it started with, so a tech can walk a
-- row of machines without stopping to tidy.
--
-- It names no component id and no machine id. `Handle.component` says
-- what a stored thing IS as a part, `Handle.components` says what the
-- machine's sockets hold, and the whole of "is this an upgrade for
-- that" is two numbers compared — which is what lets one tool serve the
-- pack's whole ladder, including rungs added after it.
--
-- No panel gating, deliberately: v1 does not ask you to unscrew a
-- machine first, and tg's bluespace RPED skips it too
-- (part_replacer.dm:70-74). A LOCK does stop it: a box whose lock is shut
-- keeps its parts from this as it does from a crowbar.
local content = {
    id = "part_replacer",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.part_replacer.name",
    name = "rapid part exchange device",
    examine = {
        flavor = "Special mechanical module made to store, sort, and apply "
            .. "standard machine parts.",
    },
    sprite = "part_replacer",
    -- tg's `/datum/storage/rped` is 50 slots of stock parts; seven is
    -- this pack's own bag size and every socket a station machine has
    -- fits inside it several times over.
    storage = { seat = "storage" },
    seats = { storage = { layout = "list", cap = 7 } },
}

content.actions = {
    action_rules.primary("replace_parts", {
        all = {
            action_rules.kind("machine"),
            action_rules.fact("target.has_components", true),
        },
    }),
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local claim = ev.claim
        if not claim or claim.kind ~= "machine" or not claim.entity then
            return { replaced = false } -- not a machine; let the click mean whatever else it means
        end
        local sockets: { PartSlotView }? = claim.entity.components
        if not sockets then
            return { replaced = false } -- nothing this one is built out of
        end
        local machine_tile = claim.entity.tile
        if machine_tile == nil or not sim.entity.in_reach(ev.actor, claim.entity) then
            return { replaced = false }
        end
        if device_link.locked(claim.entity) then
            return { refused = area_box.COVER_LOCKED }
        end
        local bag: { Handle } = ev.subject.contents or {}
        -- One part fits one socket: a bag holding a single better laser
        -- upgrades the first laser socket and not both of them.
        local remaining: { ComponentView? } = {}
        local multiple = #sockets > 1
        local fitted = 0
        for index, socket in sockets do
            local best, best_tier = nil, socket.tier
            for slot, held in bag do
                -- The first socket sees the whole bag before any transfers.
                local part = if index == 1 then held.component else remaining[slot]
                if index == 1 and multiple then
                    remaining[slot] = part
                end
                if part and part.kind == socket.kind and part.tier > best_tier then
                    best, best_tier = slot, part.tier
                end
            end
            if best then
                sim.entity.transfer({
                    entity = bag[best],
                    to = { holder = claim.entity, seat = "parts", index = index - 1 },
                    displace_to = { holder = ev.subject, seat = "storage" },
                    fallback_to = machine_tile,
                    reason = "part_swap",
                })
                remaining[best] = nil
                fitted += 1
            end
        end
        -- And then ask the machine what it is worth, whether or not a
        -- socket changed: tg calls `RefreshParts()` at the end of
        -- `exchange_parts` unconditionally (`_machinery.dm:1172`). The
        -- engine already re-asks after every swap, so this is the
        -- GESTURE's re-ask -- the one prompt in the pack that says
        -- "look at yourself again" to a machine nobody took apart, and
        -- the only caller `sim.component.refresh` has here.
        sim.component.refresh({ subject = claim.entity })
        if fitted == 0 then
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg(
                    "lunatic/tfs:items.part_replacer.nothing_in_the_exchanger_is",
                    {}
                ),
            })
        else
            sim.sound.play({ sound = "part_swap", at = ev.at })
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:items.part_replacer.swapped", {
                    count = fitted,
                }),
            })
        end
        return true
    end)
end

return content
