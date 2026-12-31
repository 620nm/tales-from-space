-- Shared declarative floor tiling table consumed by `content/compositions.luau`
-- (editor presets) and in-game tiling tools (Wave 3B RTD and floor_tile).
local paints = require("@lib/colors/paints")

local floor_tiling = {}

export type FloorSetId = "tiled" | "textured"
export type FloorKindId = "grid" | "large" | "half" | "edge" | "corner"
export type FloorDirection = "nw" | "n" | "ne" | "w" | "center" | "e" | "sw" | "s" | "se"

export type FloorSetSpec = {
    read id: FloorSetId,
    read preset_base: string,
    read label: string,
    read component_prefix: string,
}

export type FloorLayoutSpec = {
    read kind_id: FloorKindId,
    read kind_label: string,
    read suffix: string,
    read preset_suffix: string,
    read label_suffix: string,
    read seam: string,
    read directions: { FloorDirection },
}

export type FloorPaintSpec = {
    read id: string,
    read label: string,
    read color: string?,
    read swatch: string,
}

export type FloorLayerModeSpec = {
    read id: string,
    read label: string,
    read controls: { [string]: string },
}

export type ComponentLookup = {
    read set_id: FloorSetId,
    read kind_id: FloorKindId,
    read direction: FloorDirection,
}

local function layout_spec(
    kind_id: FloorKindId,
    kind_label: string,
    suffix: string,
    label_suffix: string,
    seam: string,
    directions: { FloorDirection }
): FloorLayoutSpec
    return table.freeze({
        kind_id = kind_id,
        kind_label = kind_label,
        suffix = suffix,
        preset_suffix = suffix,
        label_suffix = label_suffix,
        seam = seam,
        directions = table.freeze(directions),
    })
end

local function paint_spec(id: string, label: string, color: string?, swatch: string): FloorPaintSpec
    return table.freeze({ id = id, label = label, color = color, swatch = swatch })
end

local function layer_mode_spec(id: string, label: string, controls: { [string]: string }): FloorLayerModeSpec
    return table.freeze({ id = id, label = label, controls = table.freeze(controls) })
end

local SETS: { FloorSetSpec } = table.freeze({
    table.freeze({
        id = "tiled" :: FloorSetId,
        preset_base = "floor",
        label = "Tiled Floor",
        component_prefix = "floor_tiles",
    }),
    table.freeze({
        id = "textured" :: FloorSetId,
        preset_base = "textured_floor",
        label = "Textured Floor",
        component_prefix = "textured_floor",
    }),
})

local LAYOUTS: { FloorLayoutSpec } = table.freeze({
    layout_spec("grid", "Grid", "", "", "floor_seam", { "center" }),
    layout_spec("large", "Large", "_large", ", Large", "floor_large_seam", { "center" }),
    layout_spec("half", "Half", "_half_h", ", Half (Horizontal)", "floor_half_h_seam", { "n", "s" }),
    layout_spec("half", "Half", "_half_v", ", Half (Vertical)", "floor_half_v_seam", { "e", "w" }),
    layout_spec("edge", "Edge", "_edge_s", ", Edge (South)", "floor_edge_s_seam", { "s" }),
    layout_spec("edge", "Edge", "_edge_n", ", Edge (North)", "floor_edge_n_seam", { "n" }),
    layout_spec("edge", "Edge", "_edge_e", ", Edge (East)", "floor_edge_e_seam", { "e" }),
    layout_spec("edge", "Edge", "_edge_w", ", Edge (West)", "floor_edge_w_seam", { "w" }),
    layout_spec("corner", "Corner", "_corner_se", ", Corner (SE)", "floor_corner_se_seam", { "se" }),
    layout_spec("corner", "Corner", "_corner_nw", ", Corner (NW)", "floor_corner_nw_seam", { "nw" }),
    layout_spec("corner", "Corner", "_corner_ne", ", Corner (NE)", "floor_corner_ne_seam", { "ne" }),
    layout_spec("corner", "Corner", "_corner_sw", ", Corner (SW)", "floor_corner_sw_seam", { "sw" }),
})

local KINDS: { { read id: FloorKindId, read label: string } } = table.freeze({
    table.freeze({ id = "grid" :: FloorKindId, label = "Grid" }),
    table.freeze({ id = "large" :: FloorKindId, label = "Large" }),
    table.freeze({ id = "half" :: FloorKindId, label = "Half" }),
    table.freeze({ id = "edge" :: FloorKindId, label = "Edge" }),
    table.freeze({ id = "corner" :: FloorKindId, label = "Corner" }),
})

local PAINTS: { FloorPaintSpec } = table.freeze({
    paint_spec("gray", "Gray", nil, paints.floor.gray),
    paint_spec("white", "White", paints.floor.white, paints.floor.white),
    paint_spec("dark", "Dark", paints.floor.dark, paints.floor.dark),
})

local LAYER_MODES: { FloorLayerModeSpec } = table.freeze({
    layer_mode_spec("hide_subfloor", "Hide Subfloor", {}),
    layer_mode_spec("show_subfloor", "Show Subfloor", { power = "open", pipe = "open" }),
})

local COMPASS_SLOTS: { FloorDirection } = table.freeze({
    "nw" :: FloorDirection,
    "n" :: FloorDirection,
    "ne" :: FloorDirection,
    "w" :: FloorDirection,
    "center" :: FloorDirection,
    "e" :: FloorDirection,
    "sw" :: FloorDirection,
    "s" :: FloorDirection,
    "se" :: FloorDirection,
})

local CW_RING: { FloorDirection } = table.freeze({
    "n" :: FloorDirection,
    "ne" :: FloorDirection,
    "e" :: FloorDirection,
    "se" :: FloorDirection,
    "s" :: FloorDirection,
    "sw" :: FloorDirection,
    "w" :: FloorDirection,
    "nw" :: FloorDirection,
})

local KIND_DIRS: { [string]: { FloorDirection } } = {
    grid = table.freeze({ "center" :: FloorDirection }),
    large = table.freeze({ "center" :: FloorDirection }),
    half = table.freeze({ "n" :: FloorDirection, "s" :: FloorDirection, "e" :: FloorDirection, "w" :: FloorDirection }),
    edge = table.freeze({ "n" :: FloorDirection, "s" :: FloorDirection, "e" :: FloorDirection, "w" :: FloorDirection }),
    corner = table.freeze({ "nw" :: FloorDirection, "ne" :: FloorDirection, "se" :: FloorDirection, "sw" :: FloorDirection }),
}
table.freeze(KIND_DIRS)

-- RTD matter costs from tg `code/_globalvars/lists/rtd.dm:7-18`.
local TILED_COSTS: { [string]: number } = { grid = 4, large = 7, half = 5, edge = 5, corner = 5 }
local TEXTURED_COSTS: { [string]: number } = { grid = 5, large = 7, half = 6, edge = 6, corner = 6 }
table.freeze(TILED_COSTS)
table.freeze(TEXTURED_COSTS)
local RTD_COSTS: { [string]: { [string]: number } } = {
    tiled = TILED_COSTS,
    textured = TEXTURED_COSTS,
}
table.freeze(RTD_COSTS)

local BY_KEY: { [string]: string } = {}
local BY_COMPONENT: { [string]: ComponentLookup } = {}
local ALL_COMPONENTS: { string } = {}
for _, set_spec in SETS do
    for _, layout in LAYOUTS do
        local comp_id = set_spec.component_prefix .. layout.suffix
        ALL_COMPONENTS[#ALL_COMPONENTS + 1] = comp_id
        for _, dir in layout.directions do
            BY_KEY[set_spec.id .. ":" .. layout.kind_id .. ":" .. dir] = comp_id
        end
        BY_COMPONENT[comp_id] = table.freeze({
            set_id = set_spec.id,
            kind_id = layout.kind_id,
            direction = layout.directions[1],
        })
    end
end
table.freeze(ALL_COMPONENTS)
table.freeze(BY_KEY)
table.freeze(BY_COMPONENT)

floor_tiling.SETS = SETS
floor_tiling.LAYOUTS = LAYOUTS
floor_tiling.KINDS = KINDS
floor_tiling.PAINTS = PAINTS
floor_tiling.LAYER_MODES = LAYER_MODES
floor_tiling.COMPASS_SLOTS = COMPASS_SLOTS
floor_tiling.CW_RING = CW_RING
floor_tiling.ALL_COMPONENTS = ALL_COMPONENTS

-- Build the two neighboring multi-axis editor preset families (24 entries total).
function floor_tiling.presets(replace_components: { string }): { any }
    local out: { any } = {}
    for _, set_spec in SETS do
        for index, layout in LAYOUTS do
            local is_base = index == 1
            local preset: { [string]: any } = {
                id = set_spec.preset_base .. layout.preset_suffix,
                label = set_spec.label .. layout.label_suffix,
                category = "floors",
                replace_components = replace_components,
                components = {
                    { component = "station_base" },
                    { component = set_spec.component_prefix .. layout.suffix },
                },
                kind_id = layout.kind_id,
                kind_label = layout.kind_label,
                directions = layout.directions,
            }
            if is_base then
                preset.paints = PAINTS
                preset.layer_modes = LAYER_MODES
            else
                preset.variant_of = set_spec.preset_base
            end
            out[#out + 1] = preset
        end
    end
    return out
end

function floor_tiling.component_for(
    set_id: string,
    kind_id: string,
    direction: string
): string?
    return BY_KEY[set_id .. ":" .. kind_id .. ":" .. direction]
end

function floor_tiling.lookup_component(component_id: string): ComponentLookup?
    return BY_COMPONENT[component_id]
end

function floor_tiling.paint_for_color(hex: string?): number
    if hex == nil then
        return 1
    end
    local lower = string.lower(hex)
    for index, paint in PAINTS do
        if paint.color ~= nil and string.lower(paint.color) == lower then
            return index
        end
    end
    return 1
end

function floor_tiling.rtd_cost(set_id: string, kind_id: string): number
    local by_kind = RTD_COSTS[set_id]
    if by_kind == nil then
        return 5
    end
    return by_kind[kind_id] or 5
end

-- tg RTD.dm:357,378: deconstruction spends `cost * 0.7`.
function floor_tiling.deconstruct_cost(cost: number): number
    return (cost * 7) // 10
end

function floor_tiling.valid_directions(kind_id: string): { FloorDirection }
    return KIND_DIRS[kind_id] or KIND_DIRS.grid
end

function floor_tiling.is_valid_direction(kind_id: string, direction: string): boolean
    for _, candidate in floor_tiling.valid_directions(kind_id) do
        if candidate == direction then
            return true
        end
    end
    return false
end

function floor_tiling.snap_direction(kind_id: string, direction: string): FloorDirection
    local allowed = floor_tiling.valid_directions(kind_id)
    for _, candidate in allowed do
        if candidate == direction then
            return candidate
        end
    end
    if kind_id == "half" or kind_id == "edge" then
        return "s"
    end
    if kind_id == "corner" then
        return "se"
    end
    return allowed[1]
end

function floor_tiling.step_direction(kind_id: string, direction: string, step: number): FloorDirection
    local current = floor_tiling.snap_direction(kind_id, direction)
    local start_index: number? = nil
    for index, slot in CW_RING do
        if slot == current then
            start_index = index
            break
        end
    end
    if start_index == nil then
        return current
    end
    local count = #CW_RING
    for offset = 1, count do
        local idx = ((start_index - 1) + (offset * step)) % count + 1
        local candidate = CW_RING[idx]
        if floor_tiling.is_valid_direction(kind_id, candidate) then
            return candidate
        end
    end
    return current
end

function floor_tiling.kind_preview_sprite(set_id: string, kind_id: string, direction: string?): string
    local snapped = floor_tiling.snap_direction(kind_id, direction or "")
    local comp = floor_tiling.component_for(set_id, kind_id, snapped)
    if comp == "floor_tiles" or comp == nil then
        return "floor"
    end
    return comp
end

return table.freeze(floor_tiling)
