local catwalk_floor = require("@lib/catwalk_floor")
local floor_tiling = require("@lib/floor_tiling")
local paints = require("@lib/colors/paints")
local load_classes = require("@lib/load_classes")
local pipe_thermal = require("@lib/thermal")

local function policy(visible: boolean, accessible: boolean)
    return { appearance = visible, picking = visible, disclosure = visible,
        access = accessible, installation = accessible }
end

local function controls(visible: boolean, open_occupant_sprite: string?, open_occupant_layer: string?)
    local result = { { id = "support", descendant = "support", default = "closed",
        states = { { id = "closed", policy = policy(visible, false) } } } }
    for _, conduit in ipairs({ "power", "pipe" }) do
        table.insert(result, { id = conduit, descendant = conduit, default = "closed",
            states = {
                { id = "closed", policy = policy(visible, false) },
                { id = "open", policy = policy(true, not visible), occupant_sprite = open_occupant_sprite,
                    occupant_layer = open_occupant_layer },
            } })
    end
    return result
end

local function barrier_controls()
    local result = controls(false)
    for _, control in ipairs(result) do
        control.states = { control.states[1] }
    end
    return result
end

-- Closed catwalk floor (tg catwalk_plating.dm:18): subfloor support, power,
-- and pipe stay visible and examinable with no tool or install access.
local function catwalk_closed_controls()
    local result = {}
    for _, descendant in { "support", "power", "pipe" } do
        result[#result + 1] = {
            id = descendant,
            descendant = descendant,
            default = "closed",
            states = { { id = "closed", policy = policy(true, false) } },
        }
    end
    return result
end

-- Open catwalk floor (tg catwalk_plating.dm:39-44): plating stays protected
-- while power cables and pipes allow tooling and installation.
local function catwalk_open_controls()
    return {
        { id = "support", descendant = "support", default = "closed",
            states = { { id = "closed", policy = policy(true, false) } } },
        { id = "power", descendant = "power", default = "closed",
            states = { { id = "closed", policy = policy(true, true) } } },
        { id = "pipe", descendant = "pipe", default = "closed",
            states = { { id = "closed", policy = policy(true, true) } } },
    }
end

-- Glass floors keep subfloor conduits visible and accessible for cabling and
-- piping without prying up the pane.
local function glass_floor_controls()
    local result = { { id = "support", descendant = "support", default = "closed",
        states = { { id = "closed", policy = policy(true, false) } } } }
    for _, conduit in { "power", "pipe" } do
        result[#result + 1] = { id = conduit, descendant = conduit, default = "closed",
            states = { { id = "closed", policy = policy(true, true) } } }
    end
    return result
end

-- A translucent glazing pane keeps the grille and subfloor visible underneath
-- while stopping picking, tool access and installation from bypassing the pane.
local function glazing_controls()
    return {
        {
            id = "cover",
            descendant = "cover",
            default = "closed",
            states = {
                {
                    id = "closed",
                    policy = {
                        appearance = true,
                        picking = false,
                        disclosure = true,
                        access = false,
                        installation = false,
                    },
                },
            },
        },
    }
end

local function thermal(capacity: number, conductivity: number, emissivity: number)
    return { capacity_j_per_k = capacity, conductivity = conductivity, emissivity = emissivity }
end

local function shapes(prefix: string, channels: {string}, cable: boolean)
    local result: {[string]: {[number]: string}} = {}
    for _, channel in ipairs(channels) do
        local channel_shapes: {[number]: string} = {}
        for mask = 0, 15 do
            channel_shapes[mask] = prefix .. "_" .. channel .. "_" .. (if cable and mask == 0 then "none" else tostring(mask))
        end
        result[channel] = channel_shapes
    end
    return result
end

local power_channels = { "l1", "l2", "l3" }
local pipe_channels = { "l1", "l2", "l3", "l4", "l5" }

local function deck_run_sprites(id: string, lane: string, channels: {string}): {[string]: {[number]: string}}
    local sprite = "deck_" .. id
    local runs: {[string]: {[number]: string}} = {}
    for index, channel in channels do
        local prefix = sprite .. "_" .. lane .. "_" .. tostring(index) .. "_"
        runs[channel] = { [1] = prefix .. "n", [2] = prefix .. "s", [4] = prefix .. "e", [8] = prefix .. "w" }
    end
    return runs
end

-- The Hatch runs stay inside the tile. Only the Spine carries them above it.
local function deck_overhang_sprites(id: string, hardware: string): {[string]: string}
    local sprite = "deck_" .. id
    local overhang = {
        [sprite .. "_housing"] = sprite .. "_housing_top",
        [hardware] = hardware .. "_top",
    }
    if id == "hatch" then
        overhang[hardware .. "_s"] = hardware .. "_s_top"
    else
        local lanes: {[string]: {string}} = { pipe = pipe_channels, cable = power_channels }
        for lane, channels in lanes do
            for _, directions in deck_run_sprites(id, lane, channels) do
                for _, base in directions do
                    overhang[base] = base .. "_top"
                end
            end
        end
    end
    return overhang
end

local function deck_copper(id: string): {[string]: string}
    local accents: {[string]: string} = {}
    local copper = deck_run_sprites(id, "copper", power_channels)
    for channel, directions in deck_run_sprites(id, "cable", power_channels) do
        for facing, base in directions do
            accents[base] = copper[channel][facing]
        end
    end
    return accents
end

-- The pipe housing owns the brush and click target for both networks.
-- A live mouth shows only the runs connected on that side of this deck.
local function deck_fitting(id: string, channels: {string}, lane: string)
    local up = id == "spine"
    local pipe = lane == "pipe"
    local sprite = "deck_" .. id
    local hardware = sprite .. (if up then "_strap" else "_hinges")
    local runs = deck_run_sprites(id, lane, channels)
    return {
        id = id,
        paintable = false,
        connectivity = 15,
        allowed_channels = channels,
        connects_to_kinds = { if pipe then "standard" else "cable", "spine", "hatch" },
        cross_level_adapter = true,
        endpoint = {
            group = "deck",
            side = if up then "above" else "below",
            housing = if pipe then {
                material_component = "station_base",
                back = sprite .. "_housing",
                front = {
                    [1] = hardware,
                    [2] = if up then hardware else hardware .. "_s",
                    [4] = hardware,
                    [8] = hardware,
                },
                overhang = {
                    layer = "fixture",
                    sprites = deck_overhang_sprites(id, hardware),
                    accents = if up then deck_copper(id) else nil,
                },
                preview = sprite,
                facing = 2,
            } else nil,
        },
        shapes = { [0] = sprite },
        shapes_by_channel = runs,
    }
end

-- The mouth caps tg draws over a device's ports, joined or not
-- (filter.dm:51, vent_pump.dm:190). A device names one as `atmos.mouth_cap`.
local mouth_cap_families = { "inline", "vent", "scrub", "inje", "intake" }

local function port_shapes(channels: {string})
    local result: {[string]: any} = {}
    for index, channel in ipairs(channels) do
        local states: {[string]: any} = {}
        for _, state in ipairs({ "connected", "exposed", "half" }) do
            local sprites: {[number]: string} = {}
            local family = if state == "connected" then "intact" else state
            for _, direction in ipairs({ 1, 2, 4, 8 }) do
                sprites[direction] = "pipe_" .. family .. "_" .. channel .. "_" .. tostring(direction)
            end
            states[state] = sprites
        end
        -- PIPING_LAYER_SHIFT, five pixels per layer off the middle one
        -- (atmos_helpers.dm): a body lies on the run it stands in.
        local shift = (index - 3) * 5
        states.body_offset = { shift, shift }
        local caps: {[string]: {[number]: string}} = {}
        for _, family in ipairs(mouth_cap_families) do
            local sprites: {[number]: string} = {}
            for _, direction in ipairs({ 1, 2, 4, 8 }) do
                sprites[direction] = "pipe_cap_" .. family .. "_" .. channel .. "_" .. tostring(direction)
            end
            caps[family] = sprites
        end
        if channel == "l3" then
            caps["chamber"] = {
                [4] = "reflection_chamber_flange_east",
                [8] = "reflection_chamber_flange_west",
            }
        end
        states.caps = caps
        result[channel] = states
    end
    return result
end

-- Decks a decal may be painted on. tg attaches its decal element to any
-- /turf/open/floor, plating included, and plating is what most of this
-- station is. Lattice, catwalk and catwalk floors are gratings you
-- see the subfloor through -- paint has nothing to sit on -- and a wall
-- is not a deck.
local floor_layout_ids: { string } = table.freeze({
    "floor_tiles_large",
    "floor_tiles_half_h",
    "floor_tiles_half_v",
    "floor_tiles_edge_s",
    "floor_tiles_edge_n",
    "floor_tiles_edge_e",
    "floor_tiles_edge_w",
    "floor_tiles_corner_se",
    "floor_tiles_corner_nw",
    "floor_tiles_corner_ne",
    "floor_tiles_corner_sw",
})

local textured_layout_ids: { string } = table.freeze({
    "textured_floor_large",
    "textured_floor_half_h",
    "textured_floor_half_v",
    "textured_floor_edge_s",
    "textured_floor_edge_n",
    "textured_floor_edge_e",
    "textured_floor_edge_w",
    "textured_floor_corner_se",
    "textured_floor_corner_nw",
    "textured_floor_corner_ne",
    "textured_floor_corner_sw",
})

local decal_decks = {
    "station_base", "floor_tiles", "textured_floor", "nonslip_floor", "wood_floor",
    "carpet_red", "carpet_green", "carpet_blue", "carpet_purple",
    "carpet_orange", "carpet_black", "carpet_pink", "carpet_cyan", "carpet_deco",
    "titanium_white", "hull_plate", "reinforcement",
}
for _, id in floor_layout_ids do
    decal_decks[#decal_decks + 1] = id
end
for _, id in textured_layout_ids do
    decal_decks[#decal_decks + 1] = id
end
-- What a roof is finished and mended with goes on roofing alone.
local roofing = { "roof_membrane" }

type CardinalArt = { n: string, e: string, s: string, w: string }
type DiagonalArt = { ne: string, se: string, sw: string, nw: string }

-- A trim family is seventeen sprite names off one prefix and all
-- seventeen follow `assets/sprites/11-decals.ron`'s naming exactly.
-- Writing four families out by hand would be four chances to typo a
-- direction nobody reads.
local function cardinal_art(prefix: string, suffix: string): CardinalArt
    return { n = prefix .. suffix .. "_n", e = prefix .. suffix .. "_e",
        s = prefix .. suffix .. "_s", w = prefix .. suffix .. "_w" }
end

local function diagonal_art(prefix: string, suffix: string): DiagonalArt
    return { ne = prefix .. suffix .. "_ne", se = prefix .. suffix .. "_se",
        sw = prefix .. suffix .. "_sw", nw = prefix .. suffix .. "_nw" }
end

local function trim_decal(id: string, prefix: string, colored: boolean, opacity: number, overlay_prefix: string?, variant_of: string?)
    local overlay = if overlay_prefix ~= nil then {
        edge = cardinal_art(overlay_prefix, "_edge"), bend = diagonal_art(overlay_prefix, "_bend"),
        cap = cardinal_art(overlay_prefix, "_cap"), box = overlay_prefix .. "_box",
        corner = diagonal_art(overlay_prefix, "_corner"),
    } else nil
    return { id = id, layer = "decal", form = "trim", colored = colored,
        opacity = opacity, variant_of = variant_of, on = decal_decks,
        edge = cardinal_art(prefix, "_edge"), bend = diagonal_art(prefix, "_bend"),
        cap = cardinal_art(prefix, "_cap"), box = prefix .. "_box",
        corner = diagonal_art(prefix, "_corner"), overlay = overlay }
end

local function mark_decal(id: string, sprite: string?, facing: CardinalArt?, colored: boolean?, opacity: number?)
    return { id = id, layer = "decal", form = "mark", colored = colored or false,
        opacity = opacity or paints.decal.mark_opacity, on = decal_decks,
        sprite = sprite, facing = facing }
end

-- Fitted to the roof rather than painted on it, so opaque.
local function roof_decal(id: string, sprite: string?, facing: CardinalArt?)
    return { id = id, layer = "roof_finish", form = "mark", opacity = 255, on = roofing,
        sprite = sprite, facing = facing }
end

local decals: {any} = {
    trim_decal("trim", "decal_trim", true, paints.decal.trim_opacity),
    trim_decal("trim_fill", "decal_trim_fill", true, paints.decal.trim_opacity),
    -- Tiled-floor pattern marks: stackable per facing at trim opacity.
    mark_decal("tile_corner", nil, {
        n = "decal_tile_corner_nw",
        e = "decal_tile_corner_ne",
        s = "decal_tile_corner_se",
        w = "decal_tile_corner_sw",
    }, true, paints.decal.trim_opacity),
    mark_decal("tile_alternating", nil, {
        n = "decal_tile_alternating_nw_se",
        e = "decal_tile_alternating_ne_sw",
        s = "decal_tile_alternating_nw_se",
        w = "decal_tile_alternating_ne_sw",
    }, true, paints.decal.trim_opacity),
    -- First-party two-layer hazard stripes (default yellow #D2D53D) with untinted
    -- charcoal overlay, plus `hazard_line.warningline` (stripe-blank-stripe variant).
    trim_decal("hazard_line", "decal_hazard", true, paints.decal.mark_opacity, "decal_hazard_dark", nil),
    trim_decal("hazard_line.warningline", "decal_hazard", true, paints.decal.mark_opacity, nil, "hazard_line"),
    mark_decal("mark_square_fill", "decal_mark_square_fill", nil, true),
    mark_decal("mark_square", "decal_mark_square", nil, true),
    mark_decal("mark_loading", nil, cardinal_art("decal_mark_loading", ""), true),
    mark_decal("mark_arrow", nil, cardinal_art("decal_mark_arrow", ""), true),
    mark_decal("mark_caution", nil, cardinal_art("decal_mark_caution", ""), true),
    mark_decal("mark_stand_clear", nil, cardinal_art("decal_mark_stand_clear", ""), true),
    -- What a wound leaves: tg's splatter art (blood.dmi `gibbl1`, the
    -- first of /obj/effect/decal/cleanable/blood/splatter's five,
    -- blood.dm:271-272) in tg's deck-pool red, drawn four ways round
    -- so the wound handler can aim the spray off a blast. Colored,
    -- because the art is a grayscale mask and the red arrives as
    -- paint — and the paint is the `blood` entry below, since a
    -- script may only place a DECLARED paint (`free.play` is false).
    -- No crew tool offers this decal: spill on the deck means a
    -- wound, never a dial.
    mark_decal("spill", nil, cardinal_art("decal_spill", ""), true),
    -- The bare edge a parapet leaves open, and a repair (docs/turfs/roofing.md).
    roof_decal("roof_flashing", nil, cardinal_art("roof_flashing", "")),
    roof_decal("roof_patch", "roof_patch", nil),
}

-- The quadrant family paints halves rather than lines, so three sides of
-- it IS the whole tile: one sprite serves every cap and the box.
local tiling = trim_decal("tile", "decal_tile", true, paints.decal.trim_opacity)
tiling.box = "decal_tile_full"
tiling.cap = { n = "decal_tile_full", e = "decal_tile_full",
    s = "decal_tile_full", w = "decal_tile_full" }
table.insert(decals, 3, tiling)

local decal_palette = {}
for _, paint in paints.decal.colors do
    decal_palette[#decal_palette + 1] = { id = paint.id, color = paint.hex }
end
-- Wound-handler-only deck-pool red lives outside `paints.decal.colors` so the
-- painter dial enumerates only the thirteen tile paints.
decal_palette[#decal_palette + 1] = { id = "blood", color = paints.decal.blood_hex }

local pipe_palette = {}
local pipe_paint_labels: { [string]: string } = {}
for _, paint in paints.pipe.colors do
    local links = { paint.id, "omni" }
    if paint.id == "omni" then
        links = {}
        for _, other in paints.pipe.colors do
            links[#links + 1] = other.id
        end
    end
    pipe_palette[#pipe_palette + 1] = { id = paint.id, color = paint.hex,
        connects_to = links, connects_unpainted = true }
    pipe_paint_labels[paint.id] = paint.id
end

local channel_paints: {[string]: string} = {}
for index, channel in pipe_channels do
    channel_paints[channel] = assert(paints.pipe.defaults[index])
end
local supported = {
    substrate_support = true,
    any_component = {
        "station_base",
        "roof_membrane",
        "catwalk",
        "glass_floor",
        "reinforced_glass_floor",
        "lead_glass_floor",
        "reinforced_lead_glass_floor",
    },
}

local construction_components = { "station_base", "floor_tiles", "textured_floor", "nonslip_floor", "wood_floor",
    "carpet_red", "carpet_green", "carpet_blue", "carpet_purple",
    "carpet_orange", "carpet_black", "carpet_pink", "carpet_cyan", "carpet_deco",
    "titanium_blue", "titanium_white", "hull_plate",
    "reinforcement",
    "lattice", "catwalk", "wall", "titanium_wall", "reinforced_wall", "lead_wall", "rock",
    "grille", "window_pane", "reinforced_window_pane", "lead_window_pane", "reinforced_lead_window_pane",
    "glass_floor", "reinforced_glass_floor", "lead_glass_floor", "reinforced_lead_glass_floor" }
for _, id in floor_layout_ids do
    construction_components[#construction_components + 1] = id
end
for _, id in textured_layout_ids do
    construction_components[#construction_components + 1] = id
end
for _, id in catwalk_floor.ALL_COMPONENTS do
    construction_components[#construction_components + 1] = id
end

-- A deck or a wall is laid over roofing and leaves it in place, so taking it
-- up opens no hole. These replace the roofing too: a hole, natural ground, a
-- pane or a grating is not sealed from below.
local stripped_components = table.clone(construction_components)
stripped_components[#stripped_components + 1] = "roof_membrane"

type ShieldingLayer = { material: string, kg_per_m2: number }

-- Floor windows over an open substrate (tg /turf/open/floor/glass, glass.dm:2-85, plus
-- first-party radiologically shielded lead-glass variants): they hold a body and the air
-- (support, seal), show the level below, and support/expose cabling and piping.
-- Thermal is floor.dm:17-18 with the pack's floor emissivity; ambient is the plating's,
-- which a glass floor replaces. Light passes a floor window as sight does (undeclared
-- `light_transmission`); lead glass tints transmitted light warm steeped-tea/amber.
local LEAD_GLASS_LIGHT = { r = 1.0, g = 0.82, b = 0.38 }

type DropRow = { prototype: string, quantity: number }

-- Structural response profiles shared by terrain components.
-- Wall outcomes follow tgstation/code/game/turfs/closed/walls.dm:7,118-143
-- (middle ring dismantles to girder + sheets; innermost ring obliterates) and
-- reinforced wall/floor ladders follow reinf_walls.dm:12-17 and
-- reinforced_floor.dm:55-76; glazing/grille tiers follow window.dm:11,501-502,674-675
-- and grille.dm:16.
local function remove_response(capacity: number, absorb: number?, drops: { DropRow }?)
    return {
        capacity = capacity,
        impact = 1,
        absorb = absorb,
        thresholds = {
            {
                id = "broken",
                remaining = 0,
                becomes = { turf = "remove_component", drops = drops },
            },
        },
    }
end

local function tiled_component(id: string, label: string, sprite: string, seam: string)
    return { id = id, label = label, layer = "cover", sprite = sprite, overlay_sprite = seam, colored = true,
        cover = controls(false, nil, "exposed_cover"),
        structural_response = remove_response(30, nil, { { prototype = "floor_tile", quantity = 1 } }),
        floor_shielding = { { material = "steel", kg_per_m2 = 39 } },
        physical = { thermal = thermal(20000, 0.02, 0.5) } }
end

local function wall_response(capacity: number, absorb: number, girder: string, sheet: string, sheet_count: number)
    return {
        capacity = capacity,
        impact = 1,
        absorb = absorb,
        thresholds = {
            {
                id = "dismantled",
                remaining = 0.5,
                becomes = {
                    turf = "remove_component",
                    leaves = girder,
                    drops = { { prototype = sheet, quantity = sheet_count } },
                },
            },
            {
                id = "obliterated",
                remaining = 0,
                becomes = { turf = "remove_component" },
            },
        },
    }
end

local function glass_floor_response(reinforced: boolean)
    if reinforced then
        return remove_response(35, 14, {
            { prototype = "shard", quantity = 1 },
            { prototype = "rod", quantity = 1 },
        })
    end
    return remove_response(15, 6, { { prototype = "shard", quantity = 1 } })
end

local function window_pane_response(reinforced: boolean)
    if reinforced then
        return remove_response(25, 14, {
            { prototype = "shard", quantity = 2 },
            { prototype = "rod", quantity = 1 },
        })
    end
    return remove_response(8, 6, { { prototype = "shard", quantity = 2 } })
end

local function glass_floor(
    id: string,
    label: string,
    reinforced: boolean,
    floor_shielding: { ShieldingLayer },
    light_transmission: { r: number, g: number, b: number }?
)
    return { id = id, label = label, layer = "cover", sprite = id .. "-0", cover = glass_floor_controls(),
        floor_occupancy = { "glass" },
        structural_response = glass_floor_response(reinforced),
        floor_shielding = floor_shielding,
        physical = { ambient = 0.10, support = true, receives_gravity = true, substrate_seal = true,
            light_transmission = light_transmission, thermal = thermal(20000, 0.02, 0.5) } }
end

local function window_pane(
    id: string,
    label: string,
    sprite: string,
    reinforced: boolean,
    shielding: { ShieldingLayer },
    light_transmission: { r: number, g: number, b: number }?
)
    local physical: { [string]: any } = { retains_cell = true }
    if light_transmission ~= nil then
        physical.light_transmission = light_transmission
    end
    return {
        id = id,
        label = label,
        layer = "glazing",
        sprite = sprite,
        cover = glazing_controls(),
        occupancy = { "glass" },
        structural_response = window_pane_response(reinforced),
        shielding = shielding,
        physical = physical,
    }
end

local composition_declaration: { [string]: any } = {
    layers = {
        { id = "world" },
        { id = "substrate", parent = "world" },
        -- A tile's ground material (content/terrain.luau `face`): over the
        -- substrate it stands on and under cover, decals, residue and matter.
        { id = "ground_face", parent = "world" },
        { id = "support", parent = "cover" },
        -- Roofing and what finishes it. Children of `support`, so a station
        -- base laid over a roof covers both (a `decal` would show through).
        { id = "roofing", parent = "support" },
        { id = "roof_finish", parent = "support" },
        { id = "cover", parent = "glazing" },
        { id = "exposed_cover", parent = "cover" },
        { id = "infrastructure", parent = "cover" },
        { id = "pipe", parent = "infrastructure" },
        { id = "power", parent = "infrastructure" },
        -- Full-tile panes over a cover component (e.g. a grille): `cover` is
        -- its child so postorder draws `cover` beneath `glazing` and a glazing
        -- pane can gate picking/access/install on `cover` while keeping the
        -- mesh and subfloor visible through translucent glass.
        { id = "glazing", parent = "world" },
        -- Painted-on floor markings. A child of `world` and NOT of
        -- `cover`, deliberately: siblings keep declaration order and a
        -- descendant draws before its parent's occupants, so a `cover`
        -- child would slide UNDER the floor tile it is painted on. Here
        -- it draws over the whole cover subtree and under anything lying
        -- on the deck. Being outside `cover` also means no cover control
        -- can reach it, which is what we want: prying a tile destroys
        -- the paint on it rather than hiding it.
        { id = "decal", parent = "world" },
        -- Settled dust: over the paint and under the spills, so a blast
        -- marks the deck without hiding what is standing on it (the
        -- engine's docs/physics/residue.md; content/residue_appearances.luau).
        { id = "residue", parent = "world" },
        { id = "matter_ground", parent = "world" },
        -- Fixtures set flush in the deck: outlet ports, vents, drains and the
        -- devices in a pipe run. Over the pipes, cables and spills, and outside
        -- `standing`, so whatever stands or lies near one draws over it from
        -- any row.
        { id = "floor_fixture", parent = "world" },
        -- Open firelocks and similar shutters drop below ordinary fixtures
        -- (tg BELOW_OPEN_DOOR_LAYER, code/__DEFINES/layers.dm:232).
        { id = "below_open_door", parent = "world" },
        { id = "fixture", parent = "world" },
        -- Closets, crates and freezers draw under items: tg seats an open
        -- closet at BELOW_OBJ_LAYER (`closets.dm:249`, `layers.dm:239`).
        -- A prototype has one static layer, and tg's closed `OBJ_LAYER`
        -- equals `item`'s, so "under" is the honest choice for both states.
        { id = "low_object", parent = "world" },
        { id = "item", parent = "world" },
        -- Large loose things -- vessels, unbolted frames --
        -- draw over items. tg's own seat for a canister is above items
        -- (ABOVE_OBJ_LAYER over OBJ_LAYER over BELOW_OBJ_LAYER,
        -- layers.dm:239-244, portable_atmospherics.dm:10); the uniform
        -- rule for the whole class is this station's own.
        { id = "large_object", parent = "world" },
        -- Closed doors draw over large objects; closed firelocks draw over
        -- closed doors regardless of placement order (tg CLOSED_DOOR_LAYER,
        -- CLOSED_FIREDOOR_LAYER, code/__DEFINES/layers.dm:241-243).
        { id = "closed_door", parent = "world" },
        { id = "closed_firedoor", parent = "world" },
        { id = "lying_mob", parent = "world" },
        { id = "standing_mob", parent = "world" },
        -- Foreground tile-edge structures (south/east/west windows and windoors)
        -- draw above a standing mob on the same tile while staying inside the
        -- Y-sorted standing band so mobs on tile y + 1 draw over them.
        { id = "above_mob", parent = "world" },
        { id = "overhead_entities", parent = "world" },
        { id = "gas_haze", parent = "world" },
        -- Flames draw over the haze and under effects: they are emissive,
        -- so everything above them on the tile is lit by them.
        { id = "matter_flame", parent = "world" },
        { id = "effects", parent = "world" },
    },
    -- Upright occupants sort north-to-south across this contiguous band so
    -- tall Base-anchored fixtures overhang entities on the tile behind them.
    standing = {
        "below_open_door",
        "fixture",
        "low_object",
        "item",
        "large_object",
        "closed_door",
        "closed_firedoor",
        "lying_mob",
        "standing_mob",
        "above_mob",
    },
    occupancy = { "wall", "table", "glass", "window_face", "grille", "blob", "mob", "machine",
        "structure", "flaps", "door", "vehicle", "dense_item", "sealed_machine",
        -- A waist-high edge: it stops a walker and nothing that goes over it.
        "low_rail" },
    crossings = {
        { id = "walk", engine = "movement", passes = {} },
        { id = "spectator", passes = { "wall", "table", "glass", "window_face", "grille", "blob",
            "mob", "machine", "structure", "flaps", "door", "vehicle", "dense_item", "sealed_machine", "low_rail" } },
        { id = "shot", engine = "projectile", passes = { "table", "low_rail" } },
        -- Engine blast-wave crossing: walls, glazing, closed doors and grilles
        -- absorb the shockwave via `structural_response.absorb`; loose/non-sealing
        -- occupancy kinds let the wave wash past while still receiving hits and damage.
        { id = "blast", engine = "blast", passes = { "table", "mob", "machine", "structure",
            "sealed_machine", "flaps", "vehicle", "dense_item", "blob", "low_rail" } },
        { id = "thrown", passes = { "low_rail" } },
        { id = "gas", engine = "gas", passes = { "table", "grille", "mob", "machine",
            "structure", "vehicle", "dense_item", "low_rail" } },
        { id = "sight", engine = "sight", passes = { "table", "glass", "window_face",
            "grille", "mob", "machine", "structure", "flaps", "vehicle", "dense_item", "sealed_machine",
            "low_rail" } },
        { id = "sound", passes = { "table", "glass", "window_face", "grille", "mob",
            "machine", "structure", "flaps", "vehicle", "dense_item", "sealed_machine",
            "low_rail" } },
        { id = "spray", passes = { "table", "grille", "low_rail" } },
        -- tg extinguisher water (extinguisher.dm:324) pass_flags = PASSTABLE | PASSMACHINE |
        -- PASSSTRUCTURE | PASSGRILLE | PASSBLOB | PASSVEHICLE (effects_water.dm:6); every
        -- machine, sealed ones included, carries PASSMACHINE (_machinery.dm:95); every
        -- /obj/structure carries PASSSTRUCTURE (structures.dm:11), the mop bucket and trolley
        -- (`dense_item`, janitor.dm:3-8) included; plastic flaps are not dense and let a
        -- non-living mover through (plasticflaps.dm:8,232). No PASSMOB or PASSGLASS.
        { id = "extinguisher_spray", passes = { "table", "machine", "sealed_machine", "structure",
            "grille", "blob", "vehicle", "dense_item", "flaps", "low_rail" } },
        { id = "shutter", passes = { "door", "glass", "grille", "mob" } },
    },
    components = {
        -- Areal masses (`kg_per_m2`) use physical bulk densities (CRC Handbook of Chemistry
        -- and Physics / NIST XCOM / Schott RS-520): steel 7870, lead 11340, lead_glass 5100,
        -- titanium 4506, rock 2650, glass 2500, ice 917, wood 650 kg/m3. Decks/roofs carry
        -- `floor_shielding` (vertical crossings); walls/glazing carry whole-tile `shielding`.
        -- Strength order follows tgstation (code/__DEFINES/radiation.dm:30-36):
        -- grille < girder < window < wall < reinforced_wall < lead_wall.
        { id = "space", label = "space", layer = "substrate", sprite = "space", substrate = { vacuum_boundary = true },
            occupancy = {}, floor_occupancy = {}, physical = { ambient = 0.06 } },
        -- 0.5 m natural silicate slab (2650 kg/m3 * 0.5 m = 1325 kg/m2).
        { id = "ground", label = "ground", layer = "substrate", sprite = "ground", substrate = { vacuum_boundary = false },
            floor_occupancy = { "wall" },
            floor_shielding = { { material = "rock", kg_per_m2 = 1325 } },
            physical = { ambient = 0, support = true, thermal = thermal(20000, 0.02, 0.5) } },
        -- tg /turf/open/misc/asteroid (asteroid.dm:5-14): a natural floor under mined rock. It holds a body
        -- and receives the station field; like `ground` it is no vacuum boundary. Thermal: tg
        -- /turf/open/misc heat_capacity and thermal_conductivity (misc.dm:20-21), the pack's emissivity.
        { id = "rock_floor", label = "rock floor", layer = "substrate", sprite = "rock_floor", substrate = { vacuum_boundary = false },
            floor_occupancy = { "wall" },
            floor_shielding = { { material = "rock", kg_per_m2 = 1325 } },
            physical = { ambient = 0, support = true, receives_gravity = true, thermal = thermal(20000, 0.02, 0.5) } },
        -- tg /turf/open/misc/ice (ice.dm:1-5): the floor only frozen water's profile names, drawn as
        -- tg's unsmoothed `ice_turf-0`. Like `ground` it holds a body and is no vacuum boundary.
        -- Thermal: tg /turf/open/misc (misc.dm:20-21) verbatim, the pack's emissivity (the engine's
        -- docs/PORTING.md rules 3-4); tg's ice temperature (ice.dm:9) is not a floor's to carry.
        -- 0.5 m glacial ice sheet (917 kg/m3 * 0.5 m = 458.5 kg/m2).
        { id = "ice_floor", label = "ice sheet", layer = "substrate", sprite = "ice_floor-0", substrate = { vacuum_boundary = false },
            floor_occupancy = { "wall" },
            floor_shielding = { { material = "water", kg_per_m2 = 459 } },
            physical = { ambient = 0, support = true, thermal = thermal(20000, 0.02, 0.5) } },
        -- 1.5 cm structural steel deck sub-plating (7870 kg/m3 * 0.015 m = 118 kg/m2);
        -- topped with 5 mm `floor_tiles` (39 kg/m2) yields a 2.0 cm (157 kg/m2) steel deck.
        { id = "station_base", occludes_substrate = true, label = "plating", layer = "support", sprite = "plating",
            floor_occupancy = { "wall" },
            -- tg floor.dm:62-66: heavy blasts crack plating to lattice; devastation breaches to bare substrate.
            structural_response = {
                capacity = 100,
                impact = 1,
                absorb = 25,
                thresholds = {
                    { id = "lattice", remaining = 0.15, becomes = { turf = "lattice" } },
                    { id = "breached", remaining = 0, becomes = { turf = "bare_substrate" } },
                },
            },
            floor_shielding = { { material = "steel", kg_per_m2 = 118 } },
            physical = { ambient = 0.10, support = true, receives_gravity = true, substrate_seal = true, thermal = thermal(62500, 0.025, 0.5) } },
        -- The outside of a ceiling (docs/turfs/roofing.md). It carries what `station_base` does, but
        -- nothing fastens to it: fixtures ask for `station_base` by name. Its picture is one 2x6-tile
        -- panel whose columns step by half a panel, each panel a shade of its own.
        { id = "roof_membrane", occludes_substrate = true, label = "roofing", layer = "roofing", sprite = "roof_membrane_0_0",
            pattern = { sprite = "roof_membrane", columns = 2, rows = 6, stagger = 3,
                tints = { "#FFFFFF", "#F2F2F2", "#E6E6E6" } },
            floor_occupancy = { "wall" },
            structural_response = remove_response(70, 25, nil),
            floor_shielding = { { material = "steel", kg_per_m2 = 118 } },
            physical = { ambient = 0.10, support = true, receives_gravity = true, substrate_seal = true,
                sheds_fallout = true, thermal = thermal(62500, 0.025, 0.5) } },
        -- 5 mm steel deck tiles (7870 kg/m3 * 0.005 m = 39 kg/m2).
        { id = "floor_tiles", label = "floor", layer = "cover", sprite = "floor", overlay_sprite = "floor_seam", colored = true,
            cover = controls(false, nil, "exposed_cover"),
            structural_response = remove_response(30, nil, { { prototype = "floor_tile", quantity = 1 } }),
            floor_shielding = { { material = "steel", kg_per_m2 = 39 } },
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        tiled_component("floor_tiles_large", "large floor tile", "floor_tiles_large", "floor_large_seam"),
        tiled_component("floor_tiles_half_h", "horizontal half floor tile", "floor_tiles_half_h", "floor_half_h_seam"),
        tiled_component("floor_tiles_half_v", "vertical half floor tile", "floor_tiles_half_v", "floor_half_v_seam"),
        tiled_component("floor_tiles_edge_s", "south edge floor tile", "floor_tiles_edge_s", "floor_edge_s_seam"),
        tiled_component("floor_tiles_edge_n", "north edge floor tile", "floor_tiles_edge_n", "floor_edge_n_seam"),
        tiled_component("floor_tiles_edge_e", "east edge floor tile", "floor_tiles_edge_e", "floor_edge_e_seam"),
        tiled_component("floor_tiles_edge_w", "west edge floor tile", "floor_tiles_edge_w", "floor_edge_w_seam"),
        tiled_component("floor_tiles_corner_se", "southeast corner floor tile", "floor_tiles_corner_se", "floor_corner_se_seam"),
        tiled_component("floor_tiles_corner_nw", "northwest corner floor tile", "floor_tiles_corner_nw", "floor_corner_nw_seam"),
        tiled_component("floor_tiles_corner_ne", "northeast corner floor tile", "floor_tiles_corner_ne", "floor_corner_ne_seam"),
        tiled_component("floor_tiles_corner_sw", "southwest corner floor tile", "floor_tiles_corner_sw", "floor_corner_sw_seam"),
        -- First-party two-layer dimpled deck tiles (5 mm steel, 39 kg/m2) sharing `floor_*_seam`.
        { id = "textured_floor", label = "textured floor", layer = "cover", sprite = "textured_floor", overlay_sprite = "floor_seam", colored = true,
            cover = controls(false, nil, "exposed_cover"),
            structural_response = remove_response(30, nil, { { prototype = "floor_tile", quantity = 1 } }),
            floor_shielding = { { material = "steel", kg_per_m2 = 39 } },
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        tiled_component("textured_floor_large", "large textured floor", "textured_floor_large", "floor_large_seam"),
        tiled_component("textured_floor_half_h", "horizontal half textured floor", "textured_floor_half_h", "floor_half_h_seam"),
        tiled_component("textured_floor_half_v", "vertical half textured floor", "textured_floor_half_v", "floor_half_v_seam"),
        tiled_component("textured_floor_edge_s", "south edge textured floor", "textured_floor_edge_s", "floor_edge_s_seam"),
        tiled_component("textured_floor_edge_n", "north edge textured floor", "textured_floor_edge_n", "floor_edge_n_seam"),
        tiled_component("textured_floor_edge_e", "east edge textured floor", "textured_floor_edge_e", "floor_edge_e_seam"),
        tiled_component("textured_floor_edge_w", "west edge textured floor", "textured_floor_edge_w", "floor_edge_w_seam"),
        tiled_component("textured_floor_corner_se", "southeast corner textured floor", "textured_floor_corner_se", "floor_corner_se_seam"),
        tiled_component("textured_floor_corner_nw", "northwest corner textured floor", "textured_floor_corner_nw", "floor_corner_nw_seam"),
        tiled_component("textured_floor_corner_ne", "northeast corner textured floor", "textured_floor_corner_ne", "floor_corner_ne_seam"),
        tiled_component("textured_floor_corner_sw", "southwest corner textured floor", "textured_floor_corner_sw", "floor_corner_sw_seam"),
        -- First-party two-layer nonslip floor (banana-yellow default tint #FFC40C under untinted #4E4E4E seams).
        { id = "nonslip_floor", label = "nonslip floor", layer = "cover", sprite = "nonslip_floor", overlay_sprite = "nonslip_floor_seam", colored = true,
            cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "steel", kg_per_m2 = 39 } },
            structural_response = remove_response(30, nil, { { prototype = "floor_tile", quantity = 1 } }),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        -- 20 mm structural hardwood planking (650 kg/m3 * 0.020 m = 13 kg/m2).
        { id = "wood_floor", label = "wooden floor", layer = "cover", sprite = "wood_floor-0", cover = controls(false, nil, "exposed_cover"),
            structural_response = remove_response(30, nil, nil),
            floor_shielding = { { material = "wood", kg_per_m2 = 13 } },
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        -- Heavy commercial broadloom carpet pile (~3 kg/m2).
        { id = "carpet_red", label = "red carpet", layer = "cover", sprite = "carpet_red-0", cover = controls(false, nil, "exposed_cover"),
            structural_response = remove_response(30, nil, nil),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        { id = "carpet_green", label = "green carpet", layer = "cover", sprite = "carpet_green-0", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            structural_response = remove_response(30, nil, nil),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        { id = "carpet_blue", label = "blue carpet", layer = "cover", sprite = "carpet_blue-0", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            structural_response = remove_response(30, nil, nil),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        { id = "carpet_purple", label = "purple carpet", layer = "cover", sprite = "carpet_purple-0", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            structural_response = remove_response(30, nil, nil),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        { id = "carpet_orange", label = "orange carpet", layer = "cover", sprite = "carpet_orange-0", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            structural_response = remove_response(30, nil, nil),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        { id = "carpet_black", label = "black carpet", layer = "cover", sprite = "carpet_black-0", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            structural_response = remove_response(30, nil, nil),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        { id = "carpet_pink", label = "pink carpet", layer = "cover", sprite = "carpet_pink-0", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            structural_response = remove_response(30, nil, nil),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        { id = "carpet_cyan", label = "cyan carpet", layer = "cover", sprite = "carpet_cyan-0", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            structural_response = remove_response(30, nil, nil),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        { id = "carpet_deco", label = "deco carpet", layer = "cover", sprite = "carpet_deco", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "cloth", kg_per_m2 = 3 } },
            structural_response = remove_response(30, nil, nil),
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        -- 6 mm titanium deck tiles (4506 kg/m3 * 0.006 m = 27 kg/m2).
        { id = "titanium_blue", label = "titanium blue floor", layer = "cover", sprite = "titanium_blue", cover = controls(false, nil, "exposed_cover"),
            structural_response = remove_response(40, nil, nil),
            floor_shielding = { { material = "titanium", kg_per_m2 = 27 } },
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        -- The two plates of a ship's roof shed snow, which would hide its markings.
        { id = "titanium_white", label = "titanium white floor", layer = "cover", sprite = "titanium_white", cover = controls(false, nil, "exposed_cover"),
            floor_shielding = { { material = "titanium", kg_per_m2 = 27 } },
            structural_response = remove_response(40, nil, nil),
            physical = { sheds_fallout = true, thermal = thermal(20000, 0.02, 0.5) } },
        -- `reinforcement` as a roof: the same rods, art and heat (1 cm steel + 1 cm plasteel over plating).
        { id = "hull_plate", label = "reinforced hull plate", layer = "cover", sprite = "reinforced_floor", cover = controls(false, nil, "exposed_cover"),
            structural_response = remove_response(60, nil, { { prototype = "rod", quantity = 2 } }),
            floor_shielding = { { material = "steel", kg_per_m2 = 79 }, { material = "plasteel", kg_per_m2 = 90 } },
            physical = { sheds_fallout = true, thermal = thermal(62500, 0.01, 0.03) } },
        -- No open occupant art: the rods stay in place when exposed, so the
        -- cover keeps its own sprite with the runs disclosed over it.
        { id = "reinforcement", label = "reinforced floor", layer = "cover", sprite = "reinforced_floor", cover = controls(false, nil, "exposed_cover"),
            structural_response = remove_response(60, nil, { { prototype = "rod", quantity = 2 } }),
            floor_shielding = { { material = "steel", kg_per_m2 = 79 }, { material = "plasteel", kg_per_m2 = 90 } },
            physical = { thermal = thermal(62500, 0.01, 0.03) } },
        -- Open steel lattice (~1 mm smeared) and walkable steel catwalk grating (~2 mm smeared).
        { id = "lattice", label = "lattice", layer = "support", sprite = "lattice-0",
            structural_response = remove_response(25, nil, { { prototype = "rod", quantity = 1 } }),
            floor_shielding = { { material = "steel", kg_per_m2 = 8 } },
            physical = { support = true, handhold = true } },
        { id = "catwalk", label = "catwalk", layer = "support", sprite = "catwalk-0",
            structural_response = {
                capacity = 35,
                impact = 1,
                thresholds = {
                    {
                        id = "stripped",
                        remaining = 0.4,
                        becomes = { turf = "lattice", drops = { { prototype = "rod", quantity = 1 } } },
                    },
                    { id = "broken", remaining = 0, becomes = { turf = "remove_component" } },
                },
            },
            floor_shielding = { { material = "steel", kg_per_m2 = 16 } },
            physical = { support = true, handhold = true } },
        -- 2.0 cm twin-skin steel bulkhead (7870 kg/m3 * 0.020 m = 157 kg/m2): passes ~39% of 1 MeV gamma.
        { id = "wall", occludes_substrate = true, label = "wall", layer = "cover", sprite = "wall-0", cover = barrier_controls(),
            occupancy = { "wall" }, floor_occupancy = { "wall" },
            structural_response = wall_response(80, 25, "girder", "metal", 2),
            shielding = { { material = "steel", kg_per_m2 = 157 } },
            physical = { ambient = 0, support = true, receives_gravity = true, substrate_seal = true,
                thermal = thermal(62500, 0, 0.5) } },
        -- 3.0 cm titanium alloy shuttle bulkhead (4506 kg/m3 * 0.030 m = 135 kg/m2) over steel girder (20 kg/m2).
        { id = "titanium_wall", occludes_substrate = true, label = "titanium wall", layer = "cover", sprite = "titanium_wall-0", cover = barrier_controls(),
            occupancy = { "wall" }, floor_occupancy = { "wall" },
            structural_response = wall_response(90, 30, "girder", "titanium", 2),
            shielding = { { material = "titanium", kg_per_m2 = 135 }, { material = "steel", kg_per_m2 = 20 } },
            physical = { ambient = 0, support = true, receives_gravity = true, substrate_seal = true,
                thermal = thermal(62500, 0, 0.5) } },
        -- Heavy steel inner hull (160 kg/m2) + plasteel armor sheath (220 kg/m2): passes ~10% of 1 MeV gamma.
        { id = "reinforced_wall", occludes_substrate = true, label = "reinforced wall", layer = "cover", sprite = "reinforced_wall-0", cover = barrier_controls(),
            occupancy = { "wall" }, floor_occupancy = { "wall" },
            structural_response = wall_response(160, 60, "reinforced_girder", "plasteel", 1),
            shielding = { { material = "steel", kg_per_m2 = 160 }, { material = "plasteel", kg_per_m2 = 220 } },
            physical = { ambient = 0, support = true, receives_gravity = true, substrate_seal = true,
                thermal = thermal(312500, 0, 0.03) } },
        -- 5.0 cm solid lead radiation lining (11340 kg/m3 * 0.050 m = 567 kg/m2) in 5 mm steel casing (40 kg/m2):
        -- passes ~1.4% of 1 MeV gamma.
        { id = "lead_wall", occludes_substrate = true, label = "lead wall", layer = "cover", sprite = "lead_wall-0", cover = barrier_controls(),
            occupancy = { "wall" }, floor_occupancy = { "wall" },
            structural_response = wall_response(130, 45, "girder", "lead_sheet", 2),
            shielding = { { material = "lead", kg_per_m2 = 567 }, { material = "steel", kg_per_m2 = 40 } },
            physical = { ambient = 0, support = true, receives_gravity = true, substrate_seal = true,
                thermal = thermal(125000, 0, 0.25) } },
        -- tg /turf/closed/mineral: opaque, dense (minerals.dm:6-51, :15-16), airtight as a closed turf
        -- (_closed.dm:8 `blocks_air`). No `thermal`: it sets no heat_capacity, so INFINITY
        -- (LINDA_turf_tile.dm:5), unrepresentable; the tile keeps its substrate's.
        -- `receives_gravity` matches the walls and is unobservable: no step enters blocking rock, and
        -- a fall neither starts onto it nor lands in it (the engine's
        -- crates/lunatic-server/src/sim/movement/levels/level_body.rs:resolve_fall_step).
        -- 1.0 m solid silicate asteroid rock (2650 kg/m3 * 1.0 m = 2650 kg/m2).
        { id = "rock", occludes_substrate = true, label = "rock", layer = "cover", sprite = "rock-0",
            material_face = "wall", cover = barrier_controls(),
            occupancy = { "wall" }, floor_occupancy = { "wall" },
            structural_response = remove_response(60, 30, nil),
            shielding = { { material = "rock", kg_per_m2 = 2650 } },
            physical = { ambient = 0, support = true, receives_gravity = true, substrate_seal = true } },
        -- Bolted metal grille over `station_base`: stops bodies and shots while
        -- passing sight and air; keeps conduits visible underneath without tool access.
        -- Open steel rod mesh (~1 mm smeared steel).
        { id = "grille", label = "grille", layer = "cover", sprite = "grille", cover = controls(true),
            occupancy = { "grille" },
            structural_response = remove_response(16, 2, { { prototype = "rod", quantity = 2 } }),
            shielding = { { material = "steel", kg_per_m2 = 8 } },
            physical = { thermal = thermal(20000, 0.02, 0.5) } },
        -- Full-tile pressure glazing: 20 mm soda-lime glass (2500 kg/m3 -> 50 kg/m2) or
        -- 40 mm high-lead shielding glass (Schott RS-520, 5100 kg/m3 -> 204 kg/m2), plus
        -- embedded steel rods on reinforced variants.
        window_pane("window_pane", "window pane", "window-0", false, { { material = "glass", kg_per_m2 = 50 } }),
        window_pane("reinforced_window_pane", "reinforced window pane", "rwindow-0", true,
            { { material = "glass", kg_per_m2 = 50 }, { material = "steel", kg_per_m2 = 25 } }),
        window_pane("lead_window_pane", "lead window pane", "lead_window-0", false,
            { { material = "lead_glass", kg_per_m2 = 204 } }, LEAD_GLASS_LIGHT),
        window_pane("reinforced_lead_window_pane", "reinforced lead window pane", "rlead_window-0", true,
            { { material = "lead_glass", kg_per_m2 = 204 }, { material = "steel", kg_per_m2 = 30 } }, LEAD_GLASS_LIGHT),
        glass_floor("glass_floor", "glass floor", false, { { material = "glass", kg_per_m2 = 50 } }),
        glass_floor("reinforced_glass_floor", "reinforced glass floor", true,
            { { material = "glass", kg_per_m2 = 50 }, { material = "steel", kg_per_m2 = 25 } }),
        glass_floor("lead_glass_floor", "lead glass floor", false,
            { { material = "lead_glass", kg_per_m2 = 204 } }, LEAD_GLASS_LIGHT),
        glass_floor("reinforced_lead_glass_floor", "reinforced lead glass floor", true,
            { { material = "lead_glass", kg_per_m2 = 204 }, { material = "steel", kg_per_m2 = 30 } }, LEAD_GLASS_LIGHT),
    },
    conduits = {
        { id = "power", label = "power cable",
            name_label = "power cable",
            kind_labels = { cable = "power cable", spine = "deck spine", hatch = "deck hatch" },
            channel_labels = { l1 = "layer 1", l2 = "layer 2", l3 = "layer 3" },
            layer = "power", channels = power_channels, channel_preferences = { "l2", "l1", "l3" },
            solver = "energy", placement = supported, continuing = supported,
            -- What a panel switches whole (lib/load_classes.luau).
            load_classes = load_classes.power, default_load_class = load_classes.power_default,
            kinds = { { id = "cable", paintable = true, allowed_channels = power_channels, connects_to_kinds = { "cable", "spine", "hatch" }, connectivity = 15, shapes = {}, shapes_by_channel = shapes("cable", power_channels, true) },
                deck_fitting("spine", power_channels, "cable"),
                deck_fitting("hatch", power_channels, "cable") } },
        { id = "pipe", label = "pipe",
            name_label = "pipe",
            kind_labels = { standard = "pipe", spine = "deck spine", hatch = "deck hatch", radiator_pipe = "radiator pipe" },
            channel_labels = { l1 = "layer 1", l2 = "layer 2", l3 = "layer 3", l4 = "layer 4", l5 = "layer 5" },
            paint_labels = pipe_paint_labels,
            layer = "pipe", channels = pipe_channels, channel_preferences = { "l3", "l2", "l4", "l1", "l5" },
            solver = "matter", paints = pipe_palette, port_shapes = port_shapes(pipe_channels),
            channel_paints = channel_paints,
            kinds = { { id = "standard", paintable = true, allowed_channels = pipe_channels, connects_to_kinds = { "standard", "spine", "hatch" }, connectivity = 15, shapes = {}, shapes_by_channel = shapes("pipe", pipe_channels, false) },
                deck_fitting("spine", pipe_channels, "pipe"),
                deck_fitting("hatch", pipe_channels, "pipe"),
                { id = "radiator_pipe", paintable = false, allowed_channels = { "l2", "l3", "l4" }, connects_to_kinds = { "radiator_pipe" },
                    color = "#404040", connectivity = 15, shapes = {},
                    conducts = {
                        coefficient = pipe_thermal.radiator_coefficient,
                        min_delta_k = pipe_thermal.radiator_deadband_k,
                        liquid_coefficient = pipe_thermal.radiator_liquid_coefficient,
                        submersion_volume_m3 = pipe_thermal.radiator_submersion_volume_m3,
                    },
                    shapes_by_channel = shapes("radiator_pipe", { "l2", "l3", "l4" }, false) } } },
    },
    decals = decals,
    decal_colors = {
        paints = decal_palette,
        -- The map and the editor may name a raw color; an in-game tool
        -- may not. A shift's paint is the station's paint.
        free = { map = true, play = false },
    },
    presets = {
        -- `bare` and `rock` write the `inherit` substrate (the profile substrate
        -- at or below ground, open sky above), so painting either over an `open`
        -- hole at or below ground closes it. `open` cuts a hole on any level
        -- but the lowest, which refuses it.
        { id = "bare", label = "Bare Substrate", category = "substrates", substrate = "inherit", replace_components = stripped_components, components = {} },
        { id = "open", label = "Open (hole)", category = "substrates", substrate = "open", replace_components = stripped_components, components = {} },
        { id = "plating", label = "Station Base", category = "floors", replace_components = construction_components, components = { { component = "station_base" } } },
        { id = "roof_membrane", label = "Roofing", category = "floors", replace_components = stripped_components, components = { { component = "roof_membrane" } } },
        { id = "wood_floor", label = "Wood Floor", category = "floors", replace_components = construction_components, components = { { component = "station_base" }, { component = "wood_floor" } } },
        { id = "carpet_red", label = "Red Carpet", category = "floors", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_red" } } },
        { id = "carpet_green", label = "Green Carpet", category = "floors", variant_of = "carpet_red", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_green" } } },
        { id = "carpet_blue", label = "Blue Carpet", category = "floors", variant_of = "carpet_red", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_blue" } } },
        { id = "carpet_purple", label = "Purple Carpet", category = "floors", variant_of = "carpet_red", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_purple" } } },
        { id = "carpet_orange", label = "Orange Carpet", category = "floors", variant_of = "carpet_red", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_orange" } } },
        { id = "carpet_black", label = "Black Carpet", category = "floors", variant_of = "carpet_red", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_black" } } },
        { id = "carpet_pink", label = "Pink Carpet", category = "floors", variant_of = "carpet_red", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_pink" } } },
        { id = "carpet_cyan", label = "Cyan Carpet", category = "floors", variant_of = "carpet_red", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_cyan" } } },
        { id = "carpet_deco", label = "Deco Carpet", category = "floors", variant_of = "carpet_red", replace_components = construction_components, components = { { component = "station_base" }, { component = "carpet_deco" } } },
        { id = "titanium_blue", label = "Titanium Blue Floor", category = "floors", replace_components = construction_components, components = { { component = "station_base" }, { component = "titanium_blue" } } },
        { id = "titanium_white", label = "Titanium White Floor", category = "floors", variant_of = "titanium_blue", replace_components = construction_components, components = { { component = "station_base" }, { component = "titanium_white" } } },
        { id = "nonslip_floor", label = "Nonslip Floor", category = "floors", replace_components = construction_components, components = { { component = "station_base" }, { component = "nonslip_floor" } } },
        { id = "white_nonslip_floor", label = "White Nonslip Floor", category = "floors", variant_of = "nonslip_floor", replace_components = construction_components, components = { { component = "station_base" }, { component = "nonslip_floor", color = paints.floor.white } } },
        { id = "gray_nonslip_floor", label = "Gray Nonslip Floor", category = "floors", variant_of = "nonslip_floor", replace_components = construction_components, components = { { component = "station_base" }, { component = "nonslip_floor", color = paints.floor.gray } } },
        { id = "dark_nonslip_floor", label = "Dark Nonslip Floor", category = "floors", variant_of = "nonslip_floor", replace_components = construction_components, components = { { component = "station_base" }, { component = "nonslip_floor", color = paints.floor.dark } } },
        { id = "hull_plate", label = "Reinforced Hull Plate", category = "floors", variant_of = "reinforced_floor", replace_components = construction_components, components = { { component = "station_base" }, { component = "hull_plate" } } },
        { id = "reinforced_floor", label = "Reinforced Floor", category = "floors", replace_components = construction_components, components = { { component = "station_base" }, { component = "reinforcement" } } },
        { id = "reinforced_floor_exposed", label = "Reinforced Floor, Exposed", category = "floors", variant_of = "reinforced_floor", replace_components = construction_components, components = { { component = "station_base" },
            { component = "reinforcement", controls = { power = "open", pipe = "open" } } } },
        { id = "lattice", label = "Lattice", category = "floors", replace_components = stripped_components, components = { { component = "lattice" } } },
        { id = "catwalk", label = "Catwalk", category = "floors", replace_components = stripped_components, components = { { component = "catwalk" } } },
        { id = "wall", label = "Wall", category = "walls", replace_components = construction_components, components = { { component = "station_base" }, { component = "wall" } } },
        { id = "titanium_wall", label = "Titanium Wall", category = "walls", replace_components = construction_components, components = { { component = "station_base" }, { component = "titanium_wall" } } },
        { id = "reinforced_wall", label = "Reinforced Wall", category = "walls", variant_of = "wall", replace_components = construction_components, components = { { component = "station_base" }, { component = "reinforced_wall" } } },
        { id = "lead_wall", label = "Lead Wall", category = "walls", variant_of = "wall", replace_components = construction_components, components = { { component = "station_base" }, { component = "lead_wall" } } },
        { id = "grille", label = "Grille", category = "walls", replace_components = construction_components,
            components = { { component = "station_base" }, { component = "grille" } } },
        { id = "glass_grille", label = "Glass Grille", category = "walls", variant_of = "grille", replace_components = construction_components,
            components = { { component = "station_base" }, { component = "grille" }, { component = "window_pane" } } },
        { id = "reinforced_glass_grille", label = "Reinforced Glass Grille", category = "walls", variant_of = "grille", replace_components = construction_components,
            components = { { component = "station_base" }, { component = "grille" }, { component = "reinforced_window_pane" } } },
        { id = "lead_glass_grille", label = "Lead Glass Grille", category = "walls", variant_of = "grille", replace_components = construction_components,
            components = { { component = "station_base" }, { component = "grille" }, { component = "lead_window_pane" } } },
        { id = "reinforced_lead_glass_grille", label = "Reinforced Lead Glass Grille", category = "walls", variant_of = "grille", replace_components = construction_components,
            components = { { component = "station_base" }, { component = "grille" }, { component = "reinforced_lead_window_pane" } } },
        { id = "rock", label = "Rock", section = "natural", category = "terrain", substrate = "inherit", replace_components = stripped_components, components = { { component = "rock" } } },
        { id = "rock_floor", label = "Rock Floor", section = "natural", category = "terrain", substrate = "rock_floor", replace_components = stripped_components, components = {} },
        { id = "glass_floor", label = "Glass Floor", category = "floors", substrate = "open", replace_components = stripped_components,
            components = { { component = "glass_floor" } } },
        { id = "reinforced_glass_floor", label = "Reinforced Glass Floor", category = "floors", variant_of = "glass_floor", substrate = "open", replace_components = stripped_components,
            components = { { component = "reinforced_glass_floor" } } },
        { id = "lead_glass_floor", label = "Lead Glass Floor", category = "floors", variant_of = "glass_floor", substrate = "open", replace_components = stripped_components,
            components = { { component = "lead_glass_floor" } } },
        { id = "reinforced_lead_glass_floor", label = "Reinforced Lead Glass Floor", category = "floors", variant_of = "glass_floor", substrate = "open", replace_components = stripped_components,
            components = { { component = "reinforced_lead_glass_floor" } } },
    },
    transitions = {
        { id = "remove_catwalk", remove_components = { "catwalk" }, remove_unsupported_conduits = { "power", "pipe" } },
    },
}

for _, spec in catwalk_floor.KINDS do
    local closed_row: { [string]: any } = {
        id = spec.closed,
        label = spec.label:lower() .. " catwalk floor",
        layer = "cover",
        sprite = spec.closed_sprite,
        colored = true,
        cover = catwalk_closed_controls(),
        structural_response = remove_response(30, nil, { { prototype = "catwalk_tile", quantity = 1 } }),
        floor_shielding = { { material = spec.shielding_material, kg_per_m2 = spec.shielding_kg } },
        physical = { thermal = thermal(20000, 0.02, 0.5) },
    }
    if spec.closed_overlay ~= nil then
        closed_row.overlay_sprite = spec.closed_overlay
    end
    composition_declaration.components[#composition_declaration.components + 1] = closed_row

    local open_row: { [string]: any } = {
        id = spec.open,
        label = "open " .. spec.label:lower() .. " catwalk floor",
        layer = "cover",
        sprite = spec.open_sprite,
        colored = true,
        cover = catwalk_open_controls(),
        structural_response = remove_response(30, nil, { { prototype = "catwalk_tile", quantity = 1 } }),
        floor_shielding = { { material = spec.shielding_material, kg_per_m2 = spec.shielding_kg } },
        physical = { thermal = thermal(20000, 0.02, 0.5) },
    }
    if spec.open_overlay ~= nil then
        open_row.overlay_sprite = spec.open_overlay
    end
    composition_declaration.components[#composition_declaration.components + 1] = open_row
end

local tiled_presets = floor_tiling.presets(construction_components)
for offset, preset in tiled_presets do
    table.insert(composition_declaration.presets, 4 + offset, preset)
end

local catwalk_presets = catwalk_floor.presets(construction_components)
for offset, preset in catwalk_presets do
    table.insert(composition_declaration.presets, 4 + #tiled_presets + offset, preset)
end

return composition_declaration
