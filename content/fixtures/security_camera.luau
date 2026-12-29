-- Roster wiring for `security_camera`, `security_camera_console`, and the
-- downloadable `camera_monitor.app` laptop client (open to any operator).
local camera_console = require("@lib/security/camera_console")
local camera_network = require("@lib/security/camera_network")
local connected_clients = require("@lib/connected_clients")
local device_networking = require("@lib/device_networking")
local embedded_system = require("@lib/embedded_system")

local content = { id = "security_camera" }
if sim ~= nil then
    connected_clients.register()
    device_networking.register()
    device_networking.on_refresh(camera_network.PROTOTYPE, camera_network.sync_camera)
    device_networking.on_refresh(camera_console.PROTOTYPE, camera_console.on_network_refresh)
    device_networking.on_refresh("laptop", camera_console.on_network_refresh)
    embedded_system.register_messages()
    embedded_system.register_app({
        app_id = camera_console.APP_ID,
        filename = "camera_monitor",
        service = camera_network.SERVICE,
        title_key = "lunatic/tfs:entity.security_camera_console.name",
        sprite = "security_camera_console",
        channel = camera_console.REMOTE_CHANNEL,
        target_prototypes = { camera_console.PROTOTYPE },
        open_app = camera_console.open_remote,
        on_act = camera_console.act,
        on_close = camera_console.on_remote_close,
        on_session_sync = camera_console.sync_remote_sessions,
    })
    camera_network.on_unavailable(camera_console.on_camera_unavailable)

    for _, row in camera_network.message_keys() do
        sim.define("message", row.key, { placeholders = row.placeholders })
    end
    for _, key in camera_console.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("entity_field", camera_network.TAG_FIELD, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "server",
    })
    sim.define("entity_field", camera_network.DEACTIVATED_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("tag", camera_network.RECONNECT_TAG, {})
    sim.define("tag", camera_console.WATCH_TAG, {})

    local reconnect_sweep = sim.define("sweep", camera_network.RECONNECT_SWEEP, {
        tag = camera_network.RECONNECT_TAG,
        period_seconds = camera_network.RECONNECT_SECONDS,
        page_size = 16,
        max_pages_per_tick = 2,
    })
    reconnect_sweep:handle("sweep.page", { kind = "react" }, camera_network.on_sweep_page)

    local refresh_sweep = sim.define("sweep", camera_console.REFRESH_SWEEP, {
        tag = camera_console.WATCH_TAG,
        period_seconds = camera_console.REFRESH_SECONDS,
        page_size = 16,
        max_pages_per_tick = 2,
    })
    refresh_sweep:handle("sweep.page", { kind = "react" }, camera_console.on_sweep_page)

    local camera_behavior = sim.define(
        "behavior",
        "lunatic/tfs:" .. camera_network.PROTOTYPE,
        { prototype = camera_network.PROTOTYPE }
    )
    camera_behavior:handle("entity.initialize.done", { kind = "react" }, camera_network.on_initialized)
    camera_behavior:handle("structure.changed", { kind = "react" }, camera_network.on_changed)
    camera_behavior:handle("entity.despawn.done", { kind = "react" }, camera_network.on_despawn)
    camera_behavior:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        camera_network.on_use
    )

    local console_behavior = sim.define(
        "behavior",
        "lunatic/tfs:" .. camera_console.PROTOTYPE,
        { prototype = camera_console.PROTOTYPE }
    )
    console_behavior:handle("entity.initialize.done", { kind = "react" }, camera_console.on_initialized)
    console_behavior:handle("structure.changed", { kind = "react" }, camera_console.on_changed)
    console_behavior:handle("entity.despawn.done", { kind = "react" }, camera_console.on_despawn)
    console_behavior:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        camera_console.use
    )
    console_behavior:handle(
        "interaction.act",
        { kind = "replace", route = "act" },
        camera_console.act
    )

    sim.handle("ui.update.done", { kind = "react" }, camera_console.on_ui_update_done)
    sim.handle("camera.open.done", { kind = "react" }, camera_console.on_feed_done)
    sim.handle("camera.move.done", { kind = "react" }, camera_console.on_feed_done)
    sim.handle("link.join.done", { kind = "react" }, camera_network.on_join_done)
    sim.handle("link.directory.changed", { kind = "react" }, function()
        camera_network.on_directory_changed()
        camera_console.on_directory_changed()
    end)
    sim.handle("round.bootstrap", { kind = "react" }, function()
        embedded_system.reset()
        camera_network.reset()
        camera_console.reset()
    end)
end
return content
