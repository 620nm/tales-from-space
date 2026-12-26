local action_rules = require("@lib/action_rules")
local device_link = require("@lib/device_link")
local physical_profiles = require("@lib/physical_profiles")
local radio = require("@lib/radio")
local stock_parts = require("@lib/stock_parts")

-- An encryption key: the stock part that lends a transceiver its
-- channel (machines/transceiver.luau), and -- carried loose -- a radio
-- of its own.
--
-- tg's `/obj/item/encryptionkey` family is one blank cylinder and a
-- row of pre-cut department issues that headsets swallow
-- (code/game/objects/items/devices/radio/encryption_keys.dm). Here the
-- socket it fills is the tower's rather than the headset's, and the
-- `radio` half is the same field the headset itself declares
-- (docs/content-schema/radio.md): declaring a channel is what makes a
-- thing a radio at all, so a department key in a pocket talks and
-- hears on its word exactly as a headset does. That is intended -- the
-- key IS the radio; the tower is just the biggest thing you can plug
-- one into.
--
-- The blank base declares NO channel on purpose: a key stamped with
-- nothing is silent in a pocket and silent in a tower, and it is the
-- plain rung every mapped socket arrives holding
-- (docs/MAP-PROPERTIES.md, the property sheet). There is one tier and
-- there is not meant to be a second -- nothing about carrying a word
-- is done better by a nicer key (the network card's argument,
-- items/network_card.luau).
local content = {
    id = "encryption_key",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.encryption_key.name",
    name = "encryption key",
    sprite = "encryption_key",
    category = "machine components",
    actions = {
        action_rules.primary("restore_radio", action_rules.fact("target.proto", "transceiver")),
    },
    examine = {
        flavor = "A stubby cylinder of cipher circuitry. The word cut "
            .. "into it is the channel it talks on; blank, it says nothing.",
    },
    component = { kind = "encryption", tier = 1, efficiency = stock_parts.efficiency[1] },
    -- The department issues override ONLY the words, the picture and
    -- the channel. Never `component`: overriding a tier or an
    -- efficiency claims a rung of the ladder, and a key ladder with a
    -- rung per department would let a swap "upgrade" Lifeline into
    -- Wrench (docs/content-schema/variants.md).
    variants = {
        engineering = {
            name_label = "lunatic/tfs:entity.encryption_key.engineering.name",
            name = "encryption key (" .. radio.channels.engineering .. ")",
            sprite = "encryption_key_eng",
            radio = radio.channels.engineering,
        },
        medical = {
            name_label = "lunatic/tfs:entity.encryption_key.medical.name",
            name = "encryption key (" .. radio.channels.medical .. ")",
            sprite = "encryption_key_med",
            radio = radio.channels.medical,
        },
        security = {
            name_label = "lunatic/tfs:entity.encryption_key.security.name",
            name = "encryption key (" .. radio.channels.security .. ")",
            sprite = "encryption_key_sec",
            radio = radio.channels.security,
        },
        command = {
            name_label = "lunatic/tfs:entity.encryption_key.command.name",
            name = "encryption key (" .. radio.channels.command .. ")",
            sprite = "encryption_key_com",
            radio = radio.channels.command,
        },
        common = {
            name_label = "lunatic/tfs:entity.encryption_key.common.name",
            name = "encryption key (" .. radio.channels.common .. ")",
            sprite = "encryption_key_common",
            radio = radio.channels.common,
        },
    },
}

if sim ~= nil then
    -- A line transmitted THROUGH a carried key is delivered by this
    -- pack's signal policy rather than station-wide: `speech.radio` is
    -- scoped to the transmitting item's prototype, variants inherit
    -- the base's handler, and the policy itself lives in `lib/radio.luau`
    -- beside every number it reads (docs/luau-api/speech-radio.md).
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- Restore only an idle channel bank. A physical exchange preserves the
    -- blank key and leaves every already configured tower alone.
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev: InteractionUsePayload)
        local claim = ev.claim
        local tower: Handle? = if claim and claim.kind == "machine" then claim.entity else nil
        if tower == nil or (tower.base or tower.prototype) ~= "transceiver" then
            return { replaced = false }
        end
        local at = tower.tile
        if at == nil or not sim.entity.in_reach(ev.actor, tower) or device_link.locked(tower) then
            return { replaced = false }
        end
        local key = ev.subject.prototype
        if key == nil or radio.key_for[key] == nil then
            return { refused = "lunatic/tfs:items.encryption_key.blank" }
        end
        if radio.keyed_words(tower) ~= nil then
            return { refused = "lunatic/tfs:items.encryption_key.in_service" }
        end
        local sockets: { PartSlotView } = tower.components or {}
        for index, slot in sockets do
            if slot.kind == "encryption" and slot.item == "encryption_key" then
                sim.entity.transfer({
                    entity = ev.subject,
                    to = { holder = tower, seat = "parts", index = index - 1 },
                    displace_to = at,
                    reason = "part_swap",
                })
                return true
            end
        end
        return { replaced = false }
    end)
    script_definition:handle("speech.radio", { kind = "transform", route = "item" }, function(ev)
        return radio.deliver(ev)
    end)
end

return content
