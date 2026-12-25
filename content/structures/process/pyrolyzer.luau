local action_rules = require("@lib/action_rules")
local assembly = require("@lib/assembly")
local dock = require("@lib/dock")
local pyrolyzer = require("@lib/process/pyrolyzer")
local pyrolyzer_look = require("@lib/process/pyrolyzer_look")
local ui_label = require("@lib/ui_label")
local vessel_panel = require("@lib/vessel_panel")

-- The pyrolyzer: an electric furnace on a pipe run that cracks naphtha into
-- plastic feedstock and fuel gas (docs/PETROCHEMISTRY.md). Feed comes from
-- the inlet pipe or the vessel in the bay (lib/process/pyrolyzer.luau); the
-- one transfer row below is the whole outlet, gas only and one way.
local SHUT_CLAUSES: { action_rules.Selector } = {
    { ["not"] = action_rules.fact("target.state", "open") },
    { ["not"] = action_rules.fact("target.state", "destroyed") },
}
local SHUT: action_rules.Selector = { all = SHUT_CLAUSES }

local insert_action: { [string]: any } = dock.action()
insert_action.target = SHUT
local panel_action = vessel_panel.open_action()
panel_action.target = SHUT

-- A screwdriver takes the fronts off from any idle picture; a running
-- furnace is switched off first.
local transitions: { { [string]: any } } = {}
for _, state in { "standby", "off", "errored", "open_empty", "open_beaker" } do
    transitions[#transitions + 1] = {
        sound = "smash",
        at = state,
        tool = "screwdriver",
        to = "open",
        hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
        done = "lunatic/tfs:structures.pyrolyzer.panel_opened",
    }
end
transitions[#transitions + 1] = {
    at = "working",
    tool = "screwdriver",
    hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
    refuse = {
        { when = true, label = ui_label.pack("lunatic/tfs:structures.pyrolyzer.running_refusal") },
    },
}
transitions[#transitions + 1] = {
    sound = "smash",
    at = "open",
    tool = "screwdriver",
    to = "standby",
    hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.close_panel") },
    done = "lunatic/tfs:structures.pyrolyzer.panel_closed",
}
transitions[#transitions + 1] = {
    sound = "crowbar",
    at = "open",
    tool = "crowbar",
    hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
    secs = 4.0,
    gone = true,
    leaves = "machine_frame",
    yields = {
        ["machine_board.pyrolyzer"] = 1,
        cable_coil = 6,
        glass = 1,
    },
    start = "lunatic/tfs:structures.pyrolyzer.pry_start",
    done = "lunatic/tfs:structures.pyrolyzer.pry_done",
}
transitions[#transitions + 1] = {
    sound = "crowbar",
    at = "destroyed",
    tool = "crowbar",
    hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
    secs = 4.0,
    gone = true,
    yields = { metal = 3 },
    start = "lunatic/tfs:structures.pyrolyzer.pry_start",
    done = "lunatic/tfs:structures.pyrolyzer.wreck_cleared",
}

return {
    id = pyrolyzer.PROTOTYPE,
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.pyrolyzer.name",
    name = "pyrolyzer",
    sprite = "pyrolyzer",
    script = "pyrolyzer",
    occupancy = { "machine" },
    state_occupancy = { destroyed = {} },
    -- Stands east wherever it is put; only a ship that lands another way turns it.
    facings = { "east", "south", "west", "north" },
    default_props = { dir = "east" },
    examine = {
        flavor = "A squat electric furnace piped to a small cabinet, with a drawer under its door.",
    },
    properties = vessel_panel.tank_properties({
        ["matter.dock"] = { read = { "panel" } },
        ["dock.vessel"] = { read = { "panel" } },
        ["dock.powered"] = { read = { "panel", "script" } },
        on = { read = { "panel", "script" }, write = { "script" } },
        inverted = { read = { "panel", "script" }, write = { "script" } },
        in_kpa = { read = { "panel", "script" } },
        in_k = { read = { "panel" } },
        out_kpa = { read = { "panel", "script" } },
        out_k = { read = { "panel" } },
    }),
    gestures = { "secondary" },
    interaction_labels = {
        secondary = {
            label = "lunatic/tfs:action.pyrolyzer.open_bay",
            states = {
                open_empty = "lunatic/tfs:action.pyrolyzer.close_bay",
                open_beaker = "lunatic/tfs:action.pyrolyzer.close_bay",
                open = false,
                destroyed = false,
            },
        },
    },
    actions = { insert_action, panel_action },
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
    -- The shut case is one picture; the lamp and the fire over it tell the
    -- states apart.
    state_sprites = {
        standby = "pyrolyzer",
        off = "pyrolyzer",
        working = "pyrolyzer",
        errored = "pyrolyzer",
        open_empty = "pyrolyzer_open_empty",
        open_beaker = "pyrolyzer_open_beaker",
        open = "pyrolyzer_open",
        destroyed = "pyrolyzer_destroyed",
    },
    appearance = { layers = pyrolyzer_look.layers() },
    -- The heating element: its glow and its power draw are one thing.
    light = {
        range = 1.5,
        power = 0.35,
        color = "#F08A45",
        watts = pyrolyzer.ELEMENT_W,
        enabled = false,
    },
    atmos = {
        conduit = "pipe",
        channel = pyrolyzer.CHANNEL,
        port_channels = { pyrolyzer.CHANNEL, pyrolyzer.CHANNEL },
        ports = "binary",
        port_volume_l = 200,
        powered = true,
        -- The controls and the outlet valve; the element is `light`.
        watts = 100.0,
        fixed_body = true,
        joined_stubs = true,
        -- Small, so one beaker's gas is enough to push into a full line:
        -- 0.33 mol at 1100 K stands at 150 kPa here.
        holds = { volume_l = 20.0, rated_kpa = 1000.0 },
        transfers = {
            {
                stage = 50,
                rule = "relief",
                phase = "gas",
                from = { holder = "own" },
                to = { port = "front" },
                swap_ports = "inverted",
                when = { intact_or_leaking = true },
            },
        },
    },
    -- The pressure switch stops the feed at 600 kPa. An iron bed goes on
    -- cracking the methane already inside, one mole into two, and that is
    -- what bursts a furnace left against a shut outlet.
    failure = {
        integrity = 200,
        break_at = 0.4,
        limit_kpa = 1000,
        jitter = 0.0,
        damage_min = 15,
        damage_max = 100,
        on_break = "dump",
        broken_state = "destroyed",
        sound = "spray",
        message = "lunatic/tfs:structures.pyrolyzer.rupture",
    },
    transitions = transitions,
}
