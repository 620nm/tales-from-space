-- The electrolyzer: a beaker bay beside a Hofmann apparatus, built from a
-- machine frame and its circuitboard, that splits water into hydrogen and
-- oxygen with electricity. Water comes from the beaker or the inlet pipe,
-- and the two gases leave together by the outlet pipe, for a filter to part
-- (lib/process/open_outlet.luau with no pipe there).
-- The work is lib/process/electrolyzer.luau; here are its mouths, its cell
-- and the one row that lets gas out.
local action_rules = require("@lib/action_rules")
local assembly = require("@lib/assembly")
local dock = require("@lib/dock")
local dock_panel = require("@lib/dock_panel")
local pipe_alternate = require("@lib/pipe_alternate")
local ui_label = require("@lib/ui_label")
local electrolyzer = require("@lib/process/electrolyzer")
local electrolyzer_look = require("@lib/process/electrolyzer_look")

local STANDING: action_rules.Selector = { ["not"] = action_rules.fact("target.state", "destroyed") }
local IN_SERVICE: action_rules.Selector = {
    all = { STANDING, { ["not"] = action_rules.fact("target.state", "open") } },
}

local load_vessel = dock.action()
load_vessel.target = IN_SERVICE
local open_window = dock_panel.open_action()
open_window.target = STANDING

local OPEN_PANEL = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") }

local function unscrew(state: string): { [string]: any }
    return {
        sound = "smash",
        at = state,
        tool = "screwdriver",
        to = "open",
        hint = OPEN_PANEL,
        done = "lunatic/tfs:structures.electrolyzer.panel_opened",
    }
end

local function keep_shut(state: string, reason: string): { [string]: any }
    return {
        at = state,
        tool = "screwdriver",
        hint = OPEN_PANEL,
        refuse = { { when = true, label = ui_label.pack(reason) } },
    }
end

return {
    id = "electrolyzer",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.electrolyzer.name",
    name = "electrolyzer",
    sprite = "electrolyzer",
    script = "electrolyzer",
    properties = {
        on = { read = { "panel", "script" }, write = { "script" } },
        inverted = { read = { "panel", "script" }, write = { "script" } },
        powered = { read = { "panel", "script" } },
        in_kpa = { read = { "panel", "script" } },
        out_kpa = { read = { "panel", "script" } },
        ["dock.vessel"] = { read = { "panel" } },
        ["matter.dock"] = { read = { "panel" } },
        ["matter.port.back"] = { read = { "panel" } },
        ["matter.port.front"] = { read = { "panel" } },
    },
    gestures = { "secondary" },
    interaction_labels = {
        secondary = {
            label = "lunatic/tfs:action.electrolyzer.open_bay",
            states = {
                open_empty = "lunatic/tfs:action.electrolyzer.close_bay",
                open_beaker = "lunatic/tfs:action.electrolyzer.close_bay",
                open = false,
                destroyed = false,
            },
        },
    },
    actions = {
        load_vessel,
        pipe_alternate.action("reverse_flow", "lunatic/tfs:ui.affordance.reverse_flow", STANDING),
        open_window,
    },
    occupancy = { "machine" },
    state_occupancy = { destroyed = {} },
    -- Stands east wherever it is put; only a ship that lands another way turns it.
    facings = { "east", "south", "west", "north" },
    default_props = { dir = "east" },
    examine = {
        flavor = "A steel electrolysis cabinet beside a pair of capped glass tubes.",
    },
    seats = { dock = { shows = true, accepts = { tags = { "vessel" } } } },
    dock = { seat = "dock" },
    states = {
        "standby",
        "off",
        "working",
        "errored",
        "open_empty",
        "open_beaker",
        "open",
        "destroyed",
    },
    scripted_states = { "standby", "off", "working", "errored", "open_empty", "open_beaker" },
    state_sprites = {
        standby = "electrolyzer",
        off = "electrolyzer",
        working = "electrolyzer",
        errored = "electrolyzer",
        open_empty = "electrolyzer_open_empty",
        open_beaker = "electrolyzer_open_beaker",
        open = "electrolyzer_open",
        destroyed = "electrolyzer_destroyed",
    },
    appearance = { layers = electrolyzer_look.layers() },
    -- The cell at work: its glow, in the screen's teal, and its power draw are
    -- one thing.
    light = {
        range = 1.5,
        power = 0.15,
        color = "#469085",
        watts = electrolyzer.WATTS,
        enabled = false,
    },
    atmos = {
        conduit = "pipe",
        channel = "l3",
        port_channels = { "l3", "l3" },
        ports = "binary",
        port_volume_l = 200,
        fixed_body = true,
        joined_stubs = true,
        powered = true,
        watts = electrolyzer.CONTROL_W,
        -- The cell the gas is made in. Small, so little stays behind under
        -- the relief row's 10 kPa of friction. Switched off or unpowered the
        -- outlet valve is shut and the cell keeps what it holds.
        holds = { volume_l = 5.0, rated_kpa = electrolyzer.STOP_KPA },
        transfers = {
            {
                stage = 50,
                rule = "relief",
                phase = "gas",
                from = { holder = "own" },
                to = { port = "front" },
                target_kpa = electrolyzer.STOP_KPA,
                swap_ports = "inverted",
                when = { intact_or_leaking = true },
            },
        },
    },
    -- The machine stops at the cell's rating; only heat takes it past this.
    -- A burst cell also lets go of its pipes.
    failure = {
        integrity = 100,
        break_at = 0.5,
        limit_kpa = 6000,
        jitter = 0.0,
        damage_min = 15,
        damage_max = 100,
        on_break = "dump",
        broken_state = "destroyed",
        sound = "spray",
        message = "lunatic/tfs:structures.electrolyzer.rupture",
    },
    transitions = {
        unscrew("standby"),
        unscrew("off"),
        unscrew("errored"),
        keep_shut("working", "lunatic/tfs:structures.electrolyzer.running_refusal"),
        keep_shut("open_empty", "lunatic/tfs:structures.electrolyzer.bay_refusal"),
        keep_shut("open_beaker", "lunatic/tfs:structures.electrolyzer.bay_refusal"),
        {
            sound = "smash",
            at = "open",
            tool = "screwdriver",
            to = "standby",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.close_panel") },
            done = "lunatic/tfs:structures.electrolyzer.panel_closed",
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
                ["machine_board.electrolyzer"] = 1,
                cable_coil = 6,
                glass = 1,
            },
            start = "lunatic/tfs:structures.electrolyzer.pry_start",
            done = "lunatic/tfs:structures.electrolyzer.pry_done",
        },
        -- The board and the glass are gone, and half the frame's metal.
        {
            sound = "crowbar",
            at = "destroyed",
            tool = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            secs = 4.0,
            gone = true,
            yields = { cable_coil = 3, metal = 2 },
            start = "lunatic/tfs:structures.electrolyzer.pry_start",
            done = "lunatic/tfs:structures.electrolyzer.wreck_cleared",
        },
    },
}
