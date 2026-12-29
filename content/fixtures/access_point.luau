local area_box = require("@lib/power/area_box")
local controller = require("@lib/controller")
local media_drive = require("@lib/media_drive")
local radio_relay = require("@lib/radio_relay")
local telemetry = require("@lib/station_ai/telemetry")

-- The access point, and the one thing about it that is not mechanism.
--
-- Everything a player DOES to one of these is native and goes through a
-- held laptop's contact workspace: the address, the derived state, the
-- lock, the roster, the join candidates and the files are the target's
-- own modules (docs/LAPTOP.md, the engine's docs/pack-ui/server.md).
-- There is deliberately no handler here that joins, releases or unlocks
-- anything -- a second path to those would be a second answer to who may.
-- A disk goes into the drive through lib/media_drive.luau.
--
-- What is left is a sentence: a click that nothing took -- a bare hand,
-- a tool with no step here -- was refused by the `needs_laptop` row
-- (structures/access_point.luau), and the box says what it wants. A
-- crowbar has a row of its own: it opens the cover (lib/power/area_box.luau).
local content = {
    id = "access_point",
}

local function service_reply(ev: LinkServiceReplyPayload): ()
    telemetry.on_reply(ev)
    controller.message(ev)
end

if sim ~= nil then
    sim.define("entity_field", "lunatic/tfs:button_sequence", {
        schema = "int",
        replicate = "server",
    })
    sim.define("entity_field", "lunatic/tfs:controller_request", {
        schema = {
            kind = "list",
            max_len = 64,
            item = {
                kind = "record",
                fields = {
                    mac = { kind = "str", max_bytes = 32 },
                    seq = "int",
                },
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", "lunatic/tfs:device_outbox", {
        schema = {
            kind = "list",
            max_len = 4,
            item = {
                kind = "record",
                fields = {
                    kind = {
                        kind = "enum",
                        values = { "device.commands", "buttons", "completions" },
                    },
                    parent = { kind = "str", optional = true, max_bytes = 32 },
                    interface = { kind = "str", optional = true, max_bytes = 64 },
                    endpoint_mac = { kind = "str", optional = true, max_bytes = 32 },
                    commands = {
                        kind = "list",
                        optional = true,
                        max_len = 64,
                        item = {
                            kind = "record",
                            fields = {
                                op = {
                                    kind = "enum",
                                    values = {
                                        "open",
                                        "close",
                                        "toggle",
                                        "bolt",
                                        "emergency",
                                        "vent",
                                        "watch",
                                        "belt",
                                    },
                                },
                                mac = { kind = "str", max_bytes = 32 },
                                id = { kind = "str", max_bytes = 64 },
                                bolted = "bool?",
                                emergency = "bool?",
                                on = "bool?",
                                running = "bool?",
                                reversed = "bool?",
                                target = "float?",
                                direction = {
                                    kind = "enum",
                                    optional = true,
                                    values = { "fill", "drain" },
                                },
                                comparison = {
                                    kind = "enum",
                                    optional = true,
                                    values = { "at_least", "below" },
                                },
                                seconds = "float?",
                            },
                        },
                    },
                    events = {
                        kind = "list",
                        optional = true,
                        max_len = 16,
                        item = {
                            kind = "record",
                            fields = {
                                kind = {
                                    kind = "enum",
                                    values = { "button", "door", "pressure" },
                                },
                                sequence = "int?",
                                engineering = "bool?",
                                id = { kind = "str", optional = true, max_bytes = 64 },
                                operation = {
                                    kind = "enum",
                                    optional = true,
                                    values = { "open", "close", "set_bolted", "set_emergency" },
                                },
                                success = "bool?",
                                reason = { kind = "enum", optional = true, values = { "unsupported" } },
                            },
                        },
                    },
                },
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", "lunatic/tfs:device_sending", {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", "lunatic/tfs:device_orders", {
        schema = {
            kind = "list",
            max_len = 128,
            item = {
                kind = "record",
                fields = {
                    key = { kind = "str", max_bytes = 128 },
                    count = "int",
                    guest_id = { kind = "str", optional = true, max_bytes = 64 },
                    interface = { kind = "str", optional = true, max_bytes = 64 },
                    endpoint_mac = { kind = "str", optional = true, max_bytes = 32 },
                },
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", "lunatic/tfs:device_order_sequence", {
        schema = "int",
        replicate = "server",
    })
    sim.define("entity_field", "lunatic/tfs:controller_status", {
        schema = {
            kind = "enum",
            values = { "idle", "working", "denied", "fault", "failsafe", "unprogrammed" },
        },
        replicate = "server",
    })
    sim.define("entity_field", "lunatic/tfs:controller_timer", {
        schema = {
            kind = "record",
            fields = {
                id = { kind = "str", max_bytes = 64 },
                due = "int",
            },
        },
        replicate = "server",
    })
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload): area_box.UseResult
            if media_drive.insert(ev) then
                return true
            end
            return area_box.open(ev)
        end
    )
    script_definition:handle("structure.replace.done", { kind = "react" }, area_box.replaced)
    script_definition:handle("link.message.done", { kind = "react" }, controller.message)
    script_definition:handle("link.service.delivery", { kind = "react" }, controller.message)
    script_definition:handle("link.service.reply", { kind = "react" }, service_reply)
    -- Addressed completion is submitter delivered and therefore mod scoped;
    -- install it globally and let the controller verify the live slot.
    sim.handle("link.service.send.done", { kind = "react" }, controller.service_send_done)
    sim.handle("link.service.send.done", { kind = "react" }, telemetry.on_send_done)
    sim.handle("round.bootstrap", { kind = "react" }, telemetry.reset_all)
    -- The boot knock: a fresh host introduces its guest to the network
    -- once, whether the map placed it or an engineer built it. `origin`
    -- is the engine's own word for which (`map` before genesis, `built`
    -- after); the guest probes the air on it and latches what it found.
    -- A map's edges are sewn after this runs, so a commissioned host
    -- meets an empty room and waits for its first press to look again.
    -- No guest, no knock: the bridge's unprogrammed line is a voice and
    -- a voice needs a live actor, which boot has none of -- and a
    -- failed initializer drops the host with it.
    script_definition:handle("entity.initialize.done", { kind = "react" }, function(ev)
        if sim.disl.slot_program(ev.entity, "controller") == nil then
            return
        end
        controller.run(ev.entity, { kind = "boot", origin = ev.origin })
    end)

    -- The two stages a hub stands on, the router's exactly
    -- (fixtures/network_router.luau): the key check for a tree this box
    -- happens to top, and the hop that changes nothing. A box under a
    -- router is never asked to read -- the top is -- and still holds
    -- the words on their way up (lib/radio_relay.luau).
    script_definition:handle("radio.read", { kind = "transform", route = "read" }, radio_relay.read)
    script_definition:handle(
        "radio.carry",
        { kind = "transform", route = "carry" },
        radio_relay.carry
    )
end

return content
