local connected_clients = require("@lib/connected_clients")
local device_networking = require("@lib/device_networking")
local embedded_system = require("@lib/embedded_system")
local gas_turbine = require("@lib/power/gas_turbine")
local gas_turbine_run = require("@lib/power/gas_turbine_run")
local gas_turbine_console = require("@lib/power/gas_turbine_console")
local gas_turbine_service = require("@lib/power/gas_turbine_service")
local gas_turbine_wrench = require("@lib/power/gas_turbine_wrench")
local steam_turbine_turns = require("@lib/power/steam_turbine_turns")
local turbine_look = require("@lib/power/turbine_look")

-- The gas turbine's handlers (lib/power/gas_turbine.luau): every section
-- links the line it completes when it stands up (starting a rotor mapped
-- running), hears its own panel and turns to a wrench while it is open
-- (lib/power/gas_turbine_wrench.luau), the core rotor checks its line to
-- a bare hand and answers its `turbine.control` service on the device
-- network (lib/power/gas_turbine_service.luau), and the console picks a
-- rotor on its hub and drives it over that service
-- (lib/power/gas_turbine_console.luau). A section set running takes its
-- turns of the run (lib/power/gas_turbine_run.luau), whose record the rotor keeps.
-- Each section keeps its own lamps, gauge or rotor (lib/power/turbine_look.luau).
local content = { id = "gas_turbine" }
if sim ~= nil then
    connected_clients.register()
    device_networking.register()
    device_networking.on_refresh(
        gas_turbine.CONSOLE,
        gas_turbine_console.on_network_refresh
    )
    device_networking.on_refresh("laptop", gas_turbine_console.on_network_refresh)
    embedded_system.register_messages()
    embedded_system.register_app({
        app_id = "gas_turbine_control",
        filename = "gas_turbine_control",
        service = gas_turbine_service.SERVICE,
        access_realm = "station",
        access_permission = "engineering",
        title_key = "lunatic/tfs:entity.turbine_computer.name",
        sprite = "turbine_computer",
        channel = gas_turbine_console.REMOTE_CHANNEL,
        target_prototypes = { gas_turbine.CONSOLE, gas_turbine.CORE, gas_turbine.STEAM_CORE },
        target_mac_of = gas_turbine_console.target_mac_of,
        reauthorize_target = gas_turbine_console.reauthorize_target,
        open_app = gas_turbine_console.open_remote,
        on_act = gas_turbine_console.act,
        on_reply = gas_turbine_console.on_reply,
        on_close = gas_turbine_console.on_remote_close,
        on_session_sync = gas_turbine_console.sync_remote_sessions,
    })
    for _, key in gas_turbine.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    for _, key in gas_turbine_wrench.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    for _, key in gas_turbine_console.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("entity_field", gas_turbine.LINKED, { schema = "bool", replicate = "sight" })
    sim.define("entity_field", gas_turbine_console.TARGET, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "server",
    })
    sim.define("tag", gas_turbine_console.WATCH_TAG, {})
    local refresh_sweep = sim.define("sweep", gas_turbine_console.REFRESH_SWEEP, {
        tag = gas_turbine_console.WATCH_TAG,
        period_seconds = gas_turbine_console.REFRESH_SECONDS,
        page_size = 16,
        max_pages_per_tick = 2,
    })
    refresh_sweep:handle("sweep.page", { kind = "react" }, gas_turbine_console.on_sweep_page)
    for _, row in gas_turbine_run.messages() do
        sim.define("message", row.key, { placeholders = row.placeholders })
    end
    sim.define("entity_field", gas_turbine_run.RUN, {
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
                compressor_work = "float",
                compressor_kpa = "float",
                turbine_work = "float",
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", gas_turbine_run.PASS, {
        schema = {
            kind = "record",
            fields = { compressor = "int", turbine = "int", outlet = "int", progress = "int" },
        },
        replicate = "server",
    })
    sim.define("entity_field", gas_turbine.STARTS_RUNNING, {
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
    for _, id in gas_turbine.ALL_SECTIONS do
        local behavior = sim.define("behavior", "lunatic/tfs:" .. id, { prototype = id })
        behavior:handle(
            "entity.initialize.done",
            { kind = "react" },
            function(ev: EntityInitializeDonePayload)
                gas_turbine.on_section_initialized(ev)
                gas_turbine_run.on_section_initialized(ev)
                gas_turbine_service.on_initialized(ev)
                turbine_look.on_section_initialized(ev)
            end
        )
        behavior:handle(
            "structure.changed",
            { kind = "react" },
            function(ev: StructureChangedPayload)
                gas_turbine.on_section_changed(ev)
                gas_turbine_run.on_section_changed(ev)
                turbine_look.on_section_changed(ev)
            end
        )
        local use = gas_turbine_wrench.turn
        if id == gas_turbine.CORE or id == gas_turbine.STEAM_CORE then
            use = function(ev: InteractionUsePayload): boolean | { replaced: boolean }
                if gas_turbine_wrench.turn(ev) == true then
                    return true
                end
                return gas_turbine.check_line(ev)
            end
            behavior:handle("examine.lines", { kind = "transform" }, gas_turbine.examine_lines)
            behavior:handle(
                "link.service.delivery",
                { kind = "react" },
                gas_turbine_service.on_delivery
            )
        end
        behavior:handle("interaction.use", { kind = "replace", route = "interact" }, use)
    end
    local console = sim.define(
        "behavior",
        "lunatic/tfs:" .. gas_turbine.CONSOLE,
        { prototype = gas_turbine.CONSOLE }
    )
    console:handle(
        "entity.initialize.done",
        { kind = "react" },
        gas_turbine_console.on_initialized
    )
    console:handle("entity.despawn.done", { kind = "react" }, gas_turbine_console.on_despawn)
    console:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        gas_turbine_console.use
    )
    console:handle("interaction.act", { kind = "replace", route = "act" }, gas_turbine_console.act)
    console:handle("link.service.reply", { kind = "react" }, gas_turbine_console.on_reply)
    -- Send verdicts and directory changes name no one console; each
    -- handler filters to its own kind.
    sim.handle("link.service.send.done", { kind = "react" }, gas_turbine_console.on_send_done)
    sim.handle("ui.update.done", { kind = "react" }, gas_turbine_console.on_ui_update_done)
    sim.handle("round.bootstrap", { kind = "react" }, function()
        embedded_system.reset()
        gas_turbine_service.reset()
        gas_turbine_console.reset()
    end)
    sim.handle("link.directory.changed", { kind = "react" }, function()
        gas_turbine_service.on_directory_changed()
        gas_turbine_console.on_directory_changed()
    end)
end
return content
