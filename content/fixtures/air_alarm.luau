local air_alarm_control = require("@lib/atmos/air_alarm_control")
local modes = require("@lib/atmos/air_alarm_modes")
local network = require("@lib/atmos/air_alarm_network")

-- The air alarm: it reads the air under every fixture beside it on its hub and
-- drives the room's vents and scrubbers (`lib/atmos/air_alarm_control.luau`).
-- Slot `alarm` ships with `reference/scripts/air_alarm.luau` and controls
-- both network warnings and the firelocks on this hub.
--
-- It is deliberately NOT a radio relay: speech lines stop here.
local content = {
    id = network.PROTOTYPE,
}

if sim ~= nil then
    for _, key in air_alarm_control.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    for _, key in air_alarm_control.area_message_keys() do
        sim.define("message", key, { placeholders = { "area" } })
    end

    local mode_words: { string } = {}
    for index, mode in modes.MODES do
        mode_words[index] = mode.id
    end
    local level_words = { "warning", "hazard" }

    -- Public alert, mode and preset (sight-replicated for inspection and specs).
    sim.define("entity_field", air_alarm_control.STATUS_FIELD, {
        schema = {
            kind = "record",
            fields = {
                mode = { kind = "enum", values = mode_words },
                danger = { kind = "enum", values = { "none", "warning", "hazard" } },
                preset = {
                    kind = "enum",
                    values = { "standard", "cold_room", "kitchen", "no_checks" },
                },
                manual_alarm = "bool?",
                emagged = "bool?",
            },
        },
        replicate = "sight",
    })

    -- The alarm's own changes to its preset's limits, a row a metric.
    sim.define("entity_field", air_alarm_control.THRESHOLDS_FIELD, {
        schema = {
            kind = "list",
            max_len = 32,
            item = {
                kind = "record",
                fields = {
                    key = { kind = "str", max_bytes = 32 },
                    hazard_min = "float",
                    warning_min = "float",
                    warning_max = "float",
                    hazard_max = "float",
                },
            },
        },
        replicate = "server",
    })

    sim.define("entity_field", air_alarm_control.SPOKE_FIELD, { schema = "int", replicate = "server" })
    sim.define("entity_field", network.FAULT_FIELD, { schema = "bool", replicate = "server" })
    sim.define("entity_field", network.SAID_FIELD, {
        schema = {
            kind = "record",
            fields = {
                pressure = { kind = "enum", optional = true, values = level_words },
                oxygen = { kind = "enum", optional = true, values = level_words },
                toxic = { kind = "enum", optional = true, values = level_words },
                temperature = { kind = "enum", optional = true, values = level_words },
            },
        },
        replicate = "server",
    })

    -- Two alarms a page: each reads up to 64 tiles and may run its program.
    -- Three pages a tick, because in a breach each alarm may say two things to
    -- its hub's 65 nodes: 780 of the 1024 messages a tick delivers
    -- (content/tuning.luau). 200 alarms take 34 ticks, inside the period.
    sim.define("tag", air_alarm_control.WATCH_TAG, {})
    local watch_sweep = sim.define("sweep", air_alarm_control.WATCH_SWEEP, {
        tag = air_alarm_control.WATCH_TAG,
        period_seconds = air_alarm_control.SWEEP_SECONDS,
        page_size = 2,
        max_pages_per_tick = 3,
    })
    watch_sweep:handle("sweep.page", { kind = "react" }, air_alarm_control.on_sweep_page)

    local boot_timer = sim.define("timer", air_alarm_control.BOOT_TIMER, { scope = "entity" })
    boot_timer:handle("timer.fire", { kind = "react" }, air_alarm_control.on_boot_timer)

    local warn_timer = sim.define("timer", air_alarm_control.WARN_TIMER, { scope = "entity" })
    warn_timer:handle("timer.fire", { kind = "react" }, air_alarm_control.on_warn_timer)

    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        air_alarm_control.use
    )
    behavior:handle(
        "interaction.act",
        { kind = "replace", route = "act" },
        air_alarm_control.act
    )
    behavior:handle("latch.changed", { kind = "react" }, air_alarm_control.on_latch)
    behavior:handle("link.emit.done", { kind = "react" }, air_alarm_control.on_emit_done)
    behavior:handle("entity.initialize.done", { kind = "react" }, air_alarm_control.on_initialize)
    sim.handle("round.bootstrap", { kind = "react" }, air_alarm_control.on_round_reset)
    sim.handle("round.end", { kind = "react" }, air_alarm_control.on_round_reset)
end

return content
