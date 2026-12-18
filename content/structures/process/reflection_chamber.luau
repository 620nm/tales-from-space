local action_rules = require("@lib/action_rules")
local assembly = require("@lib/assembly")
local phase_flush_policy = require("@lib/matter/phase_flush_policy")
local pipe_alternate = require("@lib/pipe_alternate")
local ui_label = require("@lib/ui_label")
local vessel_panel = require("@lib/vessel_panel")
local reflection_chamber = require("@lib/process/reflection_chamber")

local INTACT_CLAUSES: { action_rules.Selector } = {
    { ["not"] = action_rules.fact("target.state", "broken") },
    { ["not"] = action_rules.fact("target.state", "destroyed") },
}
local INTACT_TARGET: action_rules.Selector = { all = INTACT_CLAUSES }

return {
    id = "reflection_chamber",
    entity_class = "installed",
    name_label = "lunatic/tfs:entity.reflection_chamber.name",
    name = "reflection chamber",
    sprite = "reflection_chamber",
    visual_layer = "fixture",
    script = "reflection_chamber",
    properties = vessel_panel.tank_properties({
        inverted = { read = { "panel", "script" }, write = { "script" } },
        stop_kpa = { read = { "panel", "script" }, write = { "script" } },
        target_kpa = { read = { "panel", "script" }, write = { "script" } },
        in_kpa = { read = { "panel" } },
        in_k = { read = { "panel" } },
        out_kpa = { read = { "panel" } },
        out_k = { read = { "panel" } },
    }),
    actions = phase_flush_policy.append_actions({
        pipe_alternate.action("reverse_flow", "lunatic/tfs:ui.affordance.reverse_flow", INTACT_TARGET),
        vessel_panel.open_action(),
    }, phase_flush_policy.container_actions(reflection_chamber.FLUSH_POLICY)),
    occupancy = { "machine" },
    state_occupancy = { broken = {}, destroyed = {} },
    facings = { "east" },
    examine = {
        flavor = "A tall cold-steel neutron reflector housing with opposing distribution flanges.",
    },
    states = {
        "standby",
        "subcritical",
        "critical",
        "overheated",
        "supercritical",
        "open",
        "broken",
        "destroyed",
    },
    scripted_states = {
        "standby",
        "subcritical",
        "critical",
        "overheated",
        "supercritical",
    },
    -- A map places a chamber already engaged without choosing a thermal
    -- band as a variant; the band stays a live condition of its charge.
    placement = {
        engaged = {
            field = reflection_chamber.ENABLED_VAR,
            kind = "flag",
            default = false,
            label = "lunatic/tfs:editor.reflection_chamber.engaged",
        },
    },
    state_sprites = {
        standby = "reflection_chamber",
        subcritical = {
            "reflection_chamber",
            "reflection_chamber_core_subcritical",
            "reflection_chamber_rad_green",
            "reflection_chamber_dial_low",
            "reflection_chamber_slag_clean",
            "reflection_chamber_press_low",
        },
        critical = {
            "reflection_chamber",
            "reflection_chamber_core_critical",
            "reflection_chamber_rad_green",
            "reflection_chamber_dial_nominal",
            "reflection_chamber_slag_clean",
            "reflection_chamber_press_nominal",
        },
        overheated = {
            "reflection_chamber",
            "reflection_chamber_pipe_overheated",
            "reflection_chamber_core_critical",
            "reflection_chamber_rad_yellow",
            "reflection_chamber_dial_high",
            "reflection_chamber_slag_light",
            "reflection_chamber_press_high",
        },
        supercritical = {
            "reflection_chamber",
            "reflection_chamber_pipe_supercritical",
            "reflection_chamber_core_supercritical",
            "reflection_chamber_rad_red",
            "reflection_chamber_dial_max",
            "reflection_chamber_slag_choked",
            "reflection_chamber_press_danger",
        },
        -- The deconstruction rung: the board is in and the panel is off,
        -- so the housing wears its open-panel stripes.
        open = { "reflection_chamber", "reflection_chamber_panel_open" },
        broken = "reflection_chamber_broken",
        destroyed = "reflection_chamber_destroyed",
    },
    atmos = {
        conduit = "pipe",
        channel = "l3",
        port_channels = { "l3", "l3" },
        ports = "binary",
        port_volume_l = 200,
        powered = false,
        fixed_body = true,
        joined_stubs = true,
        mouth_cap = "chamber",
        holds = {
            volume_l = 1000.0,
            rated_kpa = 4500.0,
        },
        max_kpa = 4500.0,
        stop_kpa = 4500.0,
        target_kpa = 0.0,
        transfers = {
            {
                stage = 49,
                always = true,
                rule = "convect",
                phase = "gas",
                from = { port = "back" },
                to = { holder = "own" },
                stop_kpa = "stop_kpa",
                swap_ports = "inverted",
                when = { intact_or_leaking = true },
            },
            {
                stage = 50,
                always = true,
                rule = "relief",
                phase = "gas",
                from = { holder = "own" },
                to = { port = "front" },
                trigger_from_above = "target_kpa",
                swap_ports = "inverted",
                when = { intact_or_leaking = true },
            },
        },
    },
    failure = {
        integrity = 200,
        break_at = 0.4,
        limit_kpa = 5000,
        jitter = 0.0,
        damage_min = 15,
        damage_max = 100,
        on_break = "dump",
        broken_state = "broken",
        sound = "spray",
        message = "lunatic/tfs:structures.reflection_chamber.rupture",
    },
    transitions = {
        {
            at = "standby",
            to = "open",
            tool = "screwdriver",
            sound = "smash",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
            done = "lunatic/tfs:structures.reflection_chamber.panel_opened",
        },
        {
            at = "open",
            to = "standby",
            tool = "screwdriver",
            sound = "smash",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.close_panel") },
            done = "lunatic/tfs:structures.reflection_chamber.panel_closed",
        },
        {
            at = "subcritical",
            tool = "screwdriver",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
            refuse = {
                {
                    when = true,
                    label = ui_label.pack("lunatic/tfs:structures.reflection_chamber.active_refusal"),
                },
            },
        },
        {
            at = "critical",
            tool = "screwdriver",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
            refuse = {
                {
                    when = true,
                    label = ui_label.pack("lunatic/tfs:structures.reflection_chamber.active_refusal"),
                },
            },
        },
        {
            at = "overheated",
            tool = "screwdriver",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
            refuse = {
                {
                    when = true,
                    label = ui_label.pack("lunatic/tfs:structures.reflection_chamber.active_refusal"),
                },
            },
        },
        {
            at = "supercritical",
            tool = "screwdriver",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
            refuse = {
                {
                    when = true,
                    label = ui_label.pack("lunatic/tfs:structures.reflection_chamber.active_refusal"),
                },
            },
        },
        {
            sound = "crowbar",
            at = "open",
            tool = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            secs = 4.0,
            gone = true,
            leaves = "machine_frame",
            yields = {
                ["machine_board.reflection_chamber"] = 1,
                cable_coil = 6,
                metal = 5,
            },
            start = "lunatic/tfs:structures.reflection_chamber.pry_start",
            done = "lunatic/tfs:structures.reflection_chamber.pry_done",
        },
    },
}
