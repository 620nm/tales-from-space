-- Wall-mounted shower head: empties piped liquid from its connected line
-- (default layer 1) onto its tile to wash conserved surface-film contamination
-- off standing bodies, their worn or held gear, and the fixture itself. Does
-- NOT pause, reduce, or heal ionizing radiation dose (intentionally diverging
-- from tgstation's shower; docs/RADIATION.md).
--
-- tg: /obj/machinery/shower (code/game/objects/structures/shower.dm:1,
-- icons/obj/watercloset.dmi). Bare-hand toggle, Wrench+LMB config menu
-- (0..50 L/min flow, default 10; optional electric heater default OFF / 40 C,
-- range 1..99 C), physical-only manipulation guard, and floor-drain runoff
-- live in `content/lib/radiation/decon.luau` and `shower_control.luau`.
local ui_label = require("@lib/ui_label")

local EMPTY_HAND = { fact = "held.present", value = "false" }
local HELD_WRENCH = { fact = "held.proto", value = "wrench" }
local HAND_FULL = ui_label.pack("lunatic/tfs:entity.shower.hand_full")
local MANUAL_ONLY = ui_label.pack("lunatic/tfs:entity.shower.manual_only")
local NO_MANIPULATION = { ["not"] = { fact = "actor.capability", value = "manipulation" } }

return {
    id = "shower",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "above_mob",
    energy_network = "power",
    load_class = "environment",
    corded = true,
    tap = true,
    draw_w = 0,
    name_label = "lunatic/tfs:entity.shower.name",
    name = "decontamination shower",
    sprite = "shower",
    mount = true,
    script = "shower",
    properties = {
        draw_w = { read = { "panel", "script" }, write = { "script" } },
    },
    states = { "off", "on" },
    scripted_states = { "off", "on" },
    state_sprites = {
        off = "shower",
        on = "shower",
    },
    facing_sprites = {
        off = {
            north = "shower_n",
            south = "shower_s",
            east = "shower_e",
            west = "shower_w",
        },
        on = {
            north = "shower_n",
            south = "shower_s",
            east = "shower_e",
            west = "shower_w",
        },
    },
    appearance = {
        layers = {
            "shower_water_n",
            "shower_water_s",
            "shower_water_e",
            "shower_water_w",
        },
    },
    actions = {
        {
            id = "toggle_shower",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.turn_on",
            visible = { fact = "target.state", value = "off" },
            held = EMPTY_HAND,
            needs = HAND_FULL,
            refuse = { { when = NO_MANIPULATION, label = MANUAL_ONLY } },
        },
        {
            id = "toggle_shower",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.turn_off",
            visible = { fact = "target.state", value = "on" },
            held = EMPTY_HAND,
            needs = HAND_FULL,
            refuse = { { when = NO_MANIPULATION, label = MANUAL_ONLY } },
        },
        {
            id = "configure_shower",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.configure_shower",
            held = HELD_WRENCH,
            refuse = { { when = NO_MANIPULATION, label = MANUAL_ONLY } },
        },
    },
    examine = {
        flavor = "A wall-mounted shower plumbed into a layer-1 water line. "
            .. "Click it with an empty hand to turn it on or off, or use a "
            .. "wrench to adjust its flow rate and inline heater.",
    },
    -- Unary l1 pipe mouth; native equalization stays dormant (`on = false`, no
    -- `positions`) so `content/lib/radiation/decon.luau` owns metered spraying,
    -- electric heating demand, and valve state transitions.
    atmos = {
        channel = "l1",
        conduit = "pipe",
        ports = "unary",
        port_volume_l = 200,
        on = false,
        powered = false,
        phases = { "liquid" },
        head_m = 0.5,
        one_way = true,
        rate_lps = 0.5,
        transfers = {
            {
                stage = 71,
                rule = "equalize",
                phase = "liquid",
                a = { tiles = "own" },
                b = { port = "back", stop_kpa = 5066.25 },
                full = "blocked",
                status = "work",
            },
        },
    },
    build = {
        sound = "smash",
        on = { "component:wall", "component:reinforced_wall", "component:lead_wall" },
        with = { metal = 2 },
        secs = 2.0,
        start = "lunatic/tfs:entity.shower.build.start",
        done = "lunatic/tfs:entity.shower.build.done",
    },
    transitions = {
        {
            sound = "smash",
            at = "off",
            tool = "crowbar",
            secs = 2.0,
            gone = true,
            yields = { metal = 2 },
            start = "lunatic/tfs:entity.shower.remove.start",
            done = "lunatic/tfs:entity.shower.remove.done",
        },
    },
}
