local light_flags = require("@lib/light_flags")
local light_program = require("@lib/light_program")

-- A ceiling tube in its fitting. The one thing on the station whose
-- whole job is to be looked at.
--
-- The color is per PLACEMENT, because a color is a property of the
-- tube somebody screwed in rather than of the fitting on the wall:
-- each placement chooses it through its `color` property.
--
-- `script` names the file whose handlers answer for this thing
-- (fixtures/light.luau).
return {
    id = "light",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.light.name",
    name = "light fixture",
    sprite = "light_on",
    fixture = "Light",
    mount = true,
    -- WHAT THE TUBE THROWS. tg's two numbers for the same fitting are
    -- `brightness` 8 and `bulb_power` 1 (light.dm:24-26), and the
    -- second is copied verbatim. The first is not: the falloff these
    -- tiles are lit by is this engine's own, and 6 is the radius every
    -- pool in this pack was tuned against -- so taking tg's
    -- 8 would move the light in every room for no reason anybody asked
    -- for. Six here, and tg's curve nowhere.
    --
    -- What it burns in service is its program's, and what that costs follows its
    -- brightness (lib/light_program.luau).
    light = {
        range = light_program.FITTING.range,
        power = light_program.FITTING.power,
        watts = light_program.FITTING.watts,
    },
    -- tg's AREA_USAGE_LIGHT (light.dm:12): a panel running down sheds
    -- this before it sheds the room's air (lib/power/area_power_panel.luau).
    load_class = "lighting",
    -- THE EMERGENCY CELL, tg's cell/emergency_light: 1.2 kJ
    -- (STANDARD_CELL_CHARGE × 0.12, cell.dm:237, power.dm:25), charged
    -- and drained at LIGHT_EMERGENCY_POWER_USE, 2 W (lights.dm:2,
    -- power.dm:27; light.dm:335, :339) -- ten minutes of light with no
    -- panel feeding it (lib/light_program.luau).
    store = { capacity_j = 1200, charge_w = 2, draw_w = light_program.CELL_WATTS },
    -- ON THE ROOM'S NETWORK, and never by anybody's hand. What a fitting
    -- is FOR on a network is HEARING -- the room's alarm saying the air
    -- has gone. So it is an endpoint, and `hardwired_only` says the only
    -- edge it will ever wear is one along the wire, to the nearest box it
    -- leads to (the engine's docs/content-schema/link.md). No engineer
    -- joins a light to anything, no hub offers one as a candidate, and a
    -- tube is on a room's network because it is screwed into that room's
    -- ceiling. That its mains have gone it hears from the box feeding it
    -- (lib/light_flags.luau).
    link = {
        device_link_interface = true,
        role = "endpoint",
        class = "light",
        hardwired_only = true,
        auto_join = "wire",
    },
    -- THE PROGRAM that picks its color and brightness. A hand finds nothing to
    -- open: the way in is a laptop held to it (docs/LAPTOP.md).
    ui = { modules = { "files", "editor" }, opens_on_click = false },
    files = { capacity = 32768, files = 8, seed = { { reference = "light_program" } } },
    drive = { reads = { "disl" } },
    program_slots = { { id = light_program.SLOT, file = light_program.STOCK_FILE } },
    tags = { light_flags.TAG },
    -- A lit fitting keeps its whole lit picture, `light_on`, so an
    -- examine icon or a replay still shows it lit. The `light_layer` is
    -- that tube alone, grayscale and opaque on exactly its pixels: the
    -- engine multiplies it by the color the fitting burns and draws it
    -- over, so the tube on the wall is the color of the pool on the
    -- floor (the engine's docs/content-schema/fixture-states.md, and
    -- docs/power/lit-face.md for why tg draws its tube untinted).
    states = { "on", "off", "broken", "empty", "burned" },
    state_sprites = {
        on = "light_on",
        off = "light_off",
        broken = "light_broken",
        empty = "light_empty",
        burned = "light_burned",
    },
    facing_sprites = {
        on = {
            north = "light_on_n",
            south = "light_on_s",
            east = "light_on_e",
            west = "light_on_w",
        },
        off = {
            north = "light_off_n",
            south = "light_off_s",
            east = "light_off_e",
            west = "light_off_w",
        },
        broken = {
            north = "light_broken_n",
            south = "light_broken_s",
            east = "light_broken_e",
            west = "light_broken_w",
        },
        empty = {
            north = "light_empty_n",
            south = "light_empty_s",
            east = "light_empty_e",
            west = "light_empty_w",
        },
        burned = {
            north = "light_burned_n",
            south = "light_burned_s",
            east = "light_burned_e",
            west = "light_burned_w",
        },
    },
    appearance = {
        light_layer = {
            sprite = "light_glow",
            mounted = {
                north = "light_glow_n",
                south = "light_glow_s",
                east = "light_glow_e",
                west = "light_glow_w",
            },
        },
    },
    category = "power",
    script = "light",
    actions = {
        {
            id = "change_tube",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.change_tube",
            held = {
                any = {
                    { fact = "held.proto", value = "light_tube" },
                    { fact = "held.proto", value = "light_replacer" },
                },
            },
            uses_held = true,
            suggest_implement = { item = "light_tube" },
        },
        {
            id = "check",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.check_light",
            held = { fact = "held.present", value = "false" },
        },
        -- A construction tool skips the swing and reaches the same answer. A laptop
        -- is let through to its own `connect` row.
        {
            id = "check_held",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.check_light",
            held = {
                all = {
                    { fact = "held.present", value = "true" },
                    { ["not"] = { fact = "held.proto", value = "laptop" } },
                },
            },
            visible = false,
        },
    },
    examine = {
        flavor = "A tube in a bracket. Somebody has to change these.",
    },
}
