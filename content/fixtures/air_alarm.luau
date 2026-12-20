local air_alarm_control = require("@lib/atmos/air_alarm_control")
local air_alarm_policy = require("@lib/atmos/air_alarm_policy")
local controller = require("@lib/controller")
local media_drive = require("@lib/media_drive")

-- The air alarm: room atmosphere monitor, tg modes/TLV controller over joined
-- room plumbing, and ceiling-light hazard relay (`lib/atmos/air_alarm_policy.luau`,
-- `lib/atmos/air_alarm_control.luau`, `lib/netmsg.luau`).
--
-- Network joining, locking and file storage remain native (`link`, `files`,
-- `editor`). Individual remote machine dials flow through `lib/pipe_panel.luau`;
-- room-wide tg modes (`filtering`, `contaminated`, `draft`, `refill`, `cycle`,
-- `siphon`, `panic_siphon`, `off`, plus emag-gated `flood` and `vent_siphon`)
-- and TLV threshold tables run here over `sim.query.link_members` and
-- `sim.property.set(..., remote = true)`.
--
-- It is deliberately NOT a radio relay: speech lines stop here.
local content = {
    id = "air_alarm",
}

local function on_initialize(ev: EntityInitializeDonePayload): ()
    air_alarm_control.on_initialize(ev)
    if sim.disl.slot_program(ev.entity, "controller") == nil then
        return
    end
    controller.run(ev.entity, { kind = "boot", origin = ev.origin })
end

if sim ~= nil then
    for _, key in air_alarm_policy.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end

    -- Public room alert, mode and preset status (sight-replicated for inspection/specs).
    sim.define("entity_field", air_alarm_control.STATUS_FIELD, {
        schema = {
            kind = "record",
            fields = {
                mode = { kind = "str", max_bytes = 24 },
                danger = { kind = "str", max_bytes = 16 },
                preset = { kind = "str", max_bytes = 16 },
                manual_alarm = "bool?",
                emagged = "bool?",
            },
        },
        replicate = "sight",
    })

    -- Per-alarm TLV overrides beyond the active preset (bounded to 32 rows).
    sim.define("entity_field", air_alarm_control.THRESHOLDS_FIELD, {
        schema = {
            kind = "list",
            max_len = 32,
            item = {
                kind = "record",
                fields = {
                    key = { kind = "str", max_bytes = 32 },
                    warning_min = "float",
                    hazard_min = "float",
                    warning_max = "float",
                    hazard_max = "float",
                },
            },
        },
        replicate = "server",
    })

    -- Ceiling-light relay wire flags, repair bit, and spoken-warning cooldown tick.
    sim.define("entity_field", air_alarm_control.ALARM_FLAGS_FIELD, {
        schema = {
            kind = "record",
            fields = {
                deadly = "bool?",
                unbreathable = "bool?",
                dirty = "bool?",
                warn_tick = "int?",
            },
        },
        replicate = "server",
    })

    sim.define("tag", air_alarm_control.WATCH_TAG, {})
    local watch_sweep = sim.define("sweep", air_alarm_control.WATCH_SWEEP, {
        tag = air_alarm_control.WATCH_TAG,
        period_seconds = air_alarm_control.SWEEP_SECONDS,
        page_size = 16,
        max_pages_per_tick = 2,
    })
    watch_sweep:handle("sweep.page", { kind = "react" }, air_alarm_control.on_sweep_page)

    local boot_timer = sim.define("timer", air_alarm_control.BOOT_TIMER, { scope = "entity" })
    boot_timer:handle("timer.fire", { kind = "react" }, air_alarm_control.on_boot_timer)

    local warn_timer = sim.define("timer", air_alarm_control.WARN_TIMER, { scope = "entity" })
    warn_timer:handle("timer.fire", { kind = "react" }, air_alarm_control.on_warn_timer)

    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    media_drive.attach(script_definition, air_alarm_control.open_panel)
    script_definition:handle("interaction.act", { kind = "replace", route = "act" }, air_alarm_control.handle_act)
    script_definition:handle("link.message.done", { kind = "react" }, controller.message)
    script_definition:handle("link.message.done", { kind = "react" }, air_alarm_control.on_hazard_message)
    script_definition:handle("link.emit.done", { kind = "react" }, air_alarm_control.on_emit_done)
    script_definition:handle("link.lock.done", { kind = "react" }, air_alarm_control.on_lock_done)
    script_definition:handle("entity.initialize.done", { kind = "react" }, on_initialize)
    sim.handle("round.bootstrap", { kind = "react" }, air_alarm_control.on_round_end)
    sim.handle("round.end", { kind = "react" }, air_alarm_control.on_round_end)
end

return content
