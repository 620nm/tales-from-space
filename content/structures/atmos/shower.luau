-- Wall-mounted decontamination shower: sprays piped liquid from an l3 supply
-- line onto its tile to wash conserved surface-film contamination off standing
-- bodies, their worn or held gear, and the fixture itself. Does NOT pause,
-- reduce, or heal ionizing radiation dose (intentionally diverging from
-- tgstation's shower; docs/RADIATION.md).
--
-- tg: /obj/machinery/shower (code/game/objects/structures/shower.dm:1).
-- Valve toggle, 1.0 s spray cycle, contaminated-feed spraying, and floor-drain
-- runoff live in `content/lib/radiation/decon.luau` (bound from
-- `content/main.luau`).
local ui_label = require("@lib/ui_label")

local EMPTY_HAND = { fact = "held.present", value = "false" }
local HAND_FULL = ui_label.pack("lunatic/tfs:entity.shower.hand_full")

return {
    id = "shower",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "above_mob",
    name_label = "lunatic/tfs:entity.shower.name",
    name = "decontamination shower",
    sprite = "shower",
    mount = true,
    script = "shower",
    states = { "off", "on" },
    scripted_states = { "off", "on" },
    state_sprites = {
        off = "shower",
        on = "shower_on",
    },
    facing_sprites = {
        off = {
            north = "shower_off_n",
            south = "shower_off_s",
            east = "shower_off_e",
            west = "shower_off_w",
        },
        on = {
            north = "shower_on_n",
            south = "shower_on_s",
            east = "shower_on_e",
            west = "shower_on_w",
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
        },
        {
            id = "toggle_shower",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.turn_off",
            visible = { fact = "target.state", value = "on" },
            held = EMPTY_HAND,
            needs = HAND_FULL,
        },
    },
    examine = {
        flavor = "A wall-mounted decontamination shower plumbed into a layer-3 "
            .. "water line. Sprays piped water over anyone standing beneath it "
            .. "to wash surface contamination into the floor drain.",
    },
    -- Unary l3 pipe mouth; native equalization stays dormant (`on = false`, no
    -- `positions`) so `content/lib/radiation/decon.luau` owns metered spraying
    -- and valve state transitions.
    atmos = {
        channel = "l3",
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
            tool = "wrench",
            secs = 2.0,
            gone = true,
            yields = { metal = 2 },
            start = "lunatic/tfs:entity.shower.remove.start",
            done = "lunatic/tfs:entity.shower.remove.done",
        },
    },
}
