-- The evaporator: a heated jar between two pipe ports. Liquid comes in from
-- the inlet or a docked vessel, an electric element boils it, and the gas
-- leaves by the outlet.
--
-- Ported from Baystation12's sublimator
-- (`Baystation12/code/modules/reagents/Chemistry-Sublimator.dm:34-48`),
-- a machine that turns liquids and solids into gas.
-- Three of its numbers are not here: Bay boils a flat twenty units a tick
-- (`:45`), turns them into moles by a fixed factor (`:150`) and writes the
-- gas's temperature (`:155`). Here one Mixture boils on its own phase curve
-- (../lunatic/docs/MATTER.md), so the rate, the moles and the temperature
-- are the jar's own.
--
-- ONE WAY, as Bay's is, which merges into its line and never draws from it
-- (`:156`). The two transfer rows are the whole of it: `convect` lets inlet
-- gas into the jar and `relief` lets jar gas out of the outlet, and neither
-- runs backward or carries liquid. No gas rule moves liquid from a port into
-- a holder, so lib/process/evaporator.luau tops the jar up off the inlet run.
--
-- The inlet is west and the outlet east; `inverted` swaps them.
--
-- The element draws its full wattage only while it heats, billed through
-- `light`, as Bay's is `POWER_USE_ACTIVE` while it works (`:98`), and heats
-- nothing without power (`:127-131`). Its board asks for a micro-laser, a capacitor and a
-- matter bin (`items/weapons/circuitboards/machinery/chemistry.dm:21-25`),
-- this pack's `laser`, `capacitor` and `bin` sockets; the laser says how
-- hard the element drives.
local action_rules = require("@lib/action_rules")
local assembly = require("@lib/assembly")
local dock = require("@lib/dock")
local dock_panel = require("@lib/dock_panel")
local evaporator = require("@lib/process/evaporator")
local evaporator_look = require("@lib/process/evaporator_look")
local ui_label = require("@lib/ui_label")

local OPEN_PANEL = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") }
local SHUT_CLAUSES: { action_rules.Selector } = {
    { ["not"] = action_rules.fact("target.state", "open") },
    { ["not"] = action_rules.fact("target.state", "destroyed") },
}
local SHUT: action_rules.Selector = { all = SHUT_CLAUSES }

local dock_action = dock.action()
dock_action.target = SHUT
local open_action = dock_panel.open_action()
open_action.target = SHUT

local function open_from(state: string): { [string]: any }
    return {
        sound = "smash",
        at = state,
        to = "open",
        tool = "screwdriver",
        hint = OPEN_PANEL,
        done = "lunatic/tfs:structures.evaporator.panel_opened",
    }
end

return {
    id = "evaporator",
    entity_class = "installed",
    actions = { dock_action, open_action },
    script = "evaporator",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.evaporator.name",
    name = "evaporator",
    sprite = "evaporator",
    properties = dock_panel.properties("flow_dock", { parts = true }),
    occupancy = { "machine" },
    state_occupancy = { destroyed = {} },
    -- Stands east wherever it is put; only a ship that lands another way turns it.
    facings = { "east", "south", "west", "north" },
    default_props = { dir = "east" },
    examine = {
        flavor = "A glass jar over an electric element, with a bay for one "
            .. "vessel and a pipe port on each side. Whatever boils in the "
            .. "jar leaves as gas; an ejected vessel takes the rest with it.",
    },
    seats = { dock = { shows = true, accepts = { tags = { "vessel" } } }, parts = { layout = "list", cap = 3 } },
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
    scripted_states = {
        "standby",
        "off",
        "working",
        "errored",
        "open_empty",
        "open_beaker",
    },
    -- The four shut states share one picture; layers tell them apart.
    state_sprites = {
        standby = "evaporator",
        off = "evaporator",
        working = "evaporator",
        errored = "evaporator",
        open_empty = "evaporator_open_empty",
        open_beaker = "evaporator_open_beaker",
        open = "evaporator_open",
        destroyed = "evaporator_destroyed",
    },
    appearance = { layers = evaporator_look.layers() },
    -- The heating element: its glow and its power draw are one thing.
    light = {
        range = evaporator_look.HEATER_LIGHT.range,
        power = evaporator_look.HEATER_LIGHT.power,
        color = evaporator_look.HEATER_LIGHT.color,
        watts = evaporator.ELEMENT_W,
        enabled = false,
    },
    atmos = {
        conduit = "pipe",
        channel = "l3",
        port_channels = { "l3", "l3" },
        ports = "binary",
        port_volume_l = 200,
        powered = true,
        -- The controls and the valves; the element is `light`.
        watts = 100.0,
        fixed_body = true,
        joined_stubs = true,
        holds = {
            volume_l = 5.0,
            -- The pressure the element cuts out at (lib/process/evaporator.luau).
            rated_kpa = 500.0,
        },
        transfers = {
            {
                stage = 49,
                rule = "convect",
                phase = "gas",
                from = { port = "back" },
                to = { holder = "own" },
                stop_kpa = 500.0,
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
                swap_ports = "inverted",
                when = { intact_or_leaking = true },
            },
        },
    },
    failure = {
        integrity = 200,
        break_at = 0.4,
        limit_kpa = 1000,
        jitter = 0.0,
        damage_min = 15,
        damage_max = 100,
        on_break = "dump",
        broken_state = "destroyed",
        sound = "smash",
        message = "lunatic/tfs:structures.evaporator.rupture",
    },
    parts = {
        seat = "parts",
        slots = { "laser", "capacitor", "bin" },
        scale = {
            -- The same clamp the reaction chamber carries, and the same
            -- pair of tg bookends: 0.05 is an unassembled chamber
            -- (`chem_heater.dm:17`) and 0.4 is what tg's own debug unit
            -- calls upgraded (`:390`). The capacitor and the bin are
            -- build requirements with nothing to move.
            coeff = { by = "laser", law = "multiply", clamp = { 0.05, 0.4 } },
        },
    },
    transitions = {
        open_from("standby"),
        open_from("off"),
        open_from("errored"),
        open_from("open_empty"),
        open_from("open_beaker"),
        {
            at = "working",
            tool = "screwdriver",
            hint = OPEN_PANEL,
            refuse = {
                {
                    when = true,
                    label = ui_label.pack("lunatic/tfs:structures.evaporator.working_refusal"),
                },
            },
        },
        {
            sound = "smash",
            at = "open",
            to = "standby",
            tool = "screwdriver",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.close_panel") },
            done = "lunatic/tfs:structures.evaporator.panel_closed",
        },
        {
            sound = "crowbar",
            at = "open",
            tool = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            secs = 4.0,
            gone = true,
            leaves = "machine_frame",
            -- The frame stands back up bare, so the five coils its wiring
            -- cost come back with the board's one. The sockets hand back
            -- the parts actually fitted.
            yields = {
                ["machine_board.evaporator"] = 1,
                cable_coil = 6,
                glass = 1,
            },
            start = "lunatic/tfs:structures.evaporator.pry_start",
            done = "lunatic/tfs:structures.evaporator.pry_done",
        },
        {
            sound = "crowbar",
            at = "destroyed",
            tool = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            secs = 4.0,
            gone = true,
            yields = { metal = 5 },
            start = "lunatic/tfs:structures.evaporator.pry_start",
            done = "lunatic/tfs:structures.evaporator.wreck_done",
        },
    },
}
