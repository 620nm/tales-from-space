local connected_clients = require("@lib/connected_clients")
local device_networking = require("@lib/device_networking")
local embedded_system = require("@lib/embedded_system")
local turbine = require("@lib/power/turbine")
local turbine_run = require("@lib/power/turbine_run")
local turbine_console = require("@lib/power/turbine_console")
local turbine_service = require("@lib/power/turbine_service")
local turbine_wrench = require("@lib/power/turbine_wrench")
local steam_turbine_turns = require("@lib/power/steam_turbine_turns")
local turbine_look = require("@lib/power/turbine_look")

-- The steam turbine's handlers (lib/power/turbine.luau): every section
-- links the line it completes when it stands up (starting a rotor mapped
-- running), hears its own panel and turns to a wrench while it is open
-- (lib/power/turbine_wrench.luau), the core checks its line to
-- a bare hand and answers its `turbine.control` service on the device
-- network (lib/power/turbine_service.luau), and the console picks a
-- rotor on its hub and drives it over that service
-- (lib/power/turbine_console.luau). A section set running takes its
-- turns of the run (lib/power/turbine_run.luau), whose record the rotor keeps.
-- Each section keeps its own lamps, gauge or rotor (lib/power/turbine_look.luau).
local content = { id = "turbine" }
if sim ~= nil then
    connected_clients.register()
    device_networking.register()
    device_networking.on_refresh(
        turbine.CONSOLE,
        turbine_console.on_network_refresh
    )
    device_networking.on_refresh("laptop", turbine_console.on_network_refresh)
    embedded_system.register_messages()
    embedded_system.register_app({
        app_id = "gas_turbine_control",
        filename = "gas_turbine_control",
        service = turbine_service.SERVICE,
        access_realm = "station",
        access_permission = "engineering",
        title_key = "lunatic/tfs:entity.turbine_computer.name",
        sprite = "turbine_computer",
        channel = turbine_console.REMOTE_CHANNEL,
        target_prototypes = { turbine.CONSOLE, turbine.CORE },
        target_mac_of = turbine_console.target_mac_of,
        reauthorize_target = turbine_console.reauthorize_target,
        open_app = turbine_console.open_remote,
        on_act = turbine_console.act,
        on_reply = turbine_console.on_reply,
        on_close = turbine_console.on_remote_close,
        on_session_sync = turbine_console.sync_remote_sessions,
    })
    for _, key in turbine.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    for _, key in turbine_wrench.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    for _, key in turbine_console.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("entity_field", turbine.LINKED, { schema = "bool", replicate = "sight" })
    sim.define("entity_field", turbine_console.TARGET, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "server",
    })
    sim.define("tag", turbine_console.WATCH_TAG, {})
    local refresh_sweep = sim.define("sweep", turbine_console.REFRESH_SWEEP, {
        tag = turbine_console.WATCH_TAG,
        period_seconds = turbine_console.REFRESH_SECONDS,
        page_size = 16,
        max_pages_per_tick = 2,
    })
    refresh_sweep:handle("sweep.page", { kind = "react" }, turbine_console.on_sweep_page)
    for _, row in turbine_run.messages() do
        sim.define("message", row.key, { placeholders = row.placeholders })
    end
    sim.define("entity_field", turbine_run.RUN, {
        schema = {
            kind = "record",
            fields = {
                active = "bool",
                run = "int",
                rpm = "float",
                power_w = "float",
                damage = "float",
                intake = "float",
                alarm_tick = "int",
                epoch = "int",
                beat = "int",
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", turbine_run.PASS, {
        schema = {
            kind = "record",
            fields = { compressor = "int", turbine = "int", outlet = "int", progress = "int" },
        },
        replicate = "server",
    })
    sim.define("entity_field", turbine.STARTS_RUNNING, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", steam_turbine_turns.STATE, {
        schema = {
            kind = "record",
            fields = {
                intake_kpa = "float",
                intake_temp_k = "float",
                exhaust_kpa = "float",
                exhaust_temp_k = "float",
            },
        },
        replicate = "server",
    })
    for _, id in turbine.SECTIONS do
        local behavior = sim.define("behavior", "lunatic/tfs:" .. id, { prototype = id })
        behavior:handle(
            "entity.initialize.done",
            { kind = "react" },
            function(ev: EntityInitializeDonePayload)
                turbine.on_section_initialized(ev)
                turbine_run.on_section_initialized(ev)
                turbine_service.on_initialized(ev)
                turbine_look.on_section_initialized(ev)
            end
        )
        behavior:handle(
            "structure.changed",
            { kind = "react" },
            function(ev: StructureChangedPayload)
                turbine.on_section_changed(ev)
                turbine_run.on_section_changed(ev)
                turbine_look.on_section_changed(ev)
            end
        )
        local use = turbine_wrench.turn
        if id == turbine.CORE then
            use = function(ev: InteractionUsePayload): boolean | { replaced: boolean }
                if turbine_wrench.turn(ev) == true then
                    return true
                end
                return turbine.check_line(ev)
            end
            behavior:handle("examine.lines", { kind = "transform" }, turbine.examine_lines)
            behavior:handle(
                "link.service.delivery",
                { kind = "react" },
                turbine_service.on_delivery
            )
        end
        behavior:handle("interaction.use", { kind = "replace", route = "interact" }, use)
    end
    local console = sim.define(
        "behavior",
        "lunatic/tfs:" .. turbine.CONSOLE,
        { prototype = turbine.CONSOLE }
    )
    console:handle(
        "entity.initialize.done",
        { kind = "react" },
        turbine_console.on_initialized
    )
    console:handle("entity.despawn.done", { kind = "react" }, turbine_console.on_despawn)
    console:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        turbine_console.use
    )
    console:handle("interaction.act", { kind = "replace", route = "act" }, turbine_console.act)
    console:handle("link.service.reply", { kind = "react" }, turbine_console.on_reply)
    -- Send verdicts and directory changes name no one console; each
    -- handler filters to its own kind.
    sim.handle("link.service.send.done", { kind = "react" }, turbine_console.on_send_done)
    sim.handle("ui.update.done", { kind = "react" }, turbine_console.on_ui_update_done)
    sim.handle("round.bootstrap", { kind = "react" }, function()
        embedded_system.reset()
        turbine_service.reset()
        turbine_console.reset()
    end)
    sim.handle("link.directory.changed", { kind = "react" }, function()
        turbine_service.on_directory_changed()
        turbine_console.on_directory_changed()
    end)
end
return content
