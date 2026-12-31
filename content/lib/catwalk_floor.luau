-- Shared declarative catwalk floor table (tg `catwalk_plating.dm`) consumed by
-- `content/compositions.luau`, the `catwalk_tile` stack menu, `screwdriver`,
-- `crowbar`, `rpd`, `atmos_resin_projector`, `floor_tile`, and `rtd`.
local action_rules = require("@lib/action_rules")
local paints = require("@lib/colors/paints")

local catwalk_floor = {}

export type CatwalkKindId = "iron" | "smooth_iron" | "maintenance" | "titanium"

export type CatwalkKindSpec = {
    read id: CatwalkKindId,
    read label: string,
    read open_label: string,
    read closed: string,
    read open: string,
    read preset_closed: string,
    read preset_open: string,
    read closed_sprite: string,
    read closed_overlay: string?,
    read open_sprite: string,
    read open_overlay: string?,
    read shielding_material: string,
    read shielding_kg: number,
}

export type CatwalkPaintSpec = {
    read id: string,
    read label: string,
    read color: string?,
    read swatch: string,
}

local function kind_spec(
    id: CatwalkKindId,
    label: string,
    open_label: string,
    closed: string,
    open: string,
    preset_closed: string,
    preset_open: string,
    closed_sprite: string,
    closed_overlay: string?,
    open_sprite: string,
    open_overlay: string?,
    shielding_material: string,
    shielding_kg: number
): CatwalkKindSpec
    return table.freeze({
        id = id,
        label = label,
        open_label = open_label,
        closed = closed,
        open = open,
        preset_closed = preset_closed,
        preset_open = preset_open,
        closed_sprite = closed_sprite,
        closed_overlay = closed_overlay,
        open_sprite = open_sprite,
        open_overlay = open_overlay,
        shielding_material = shielding_material,
        shielding_kg = shielding_kg,
    })
end

local function paint_spec(id: string, label: string, color: string?, swatch: string): CatwalkPaintSpec
    return table.freeze({ id = id, label = label, color = color, swatch = swatch })
end

-- Walkable steel (~2 mm smeared, 16 kg/m2) or titanium (~2.7 mm smeared, 12 kg/m2)
-- grating seated over `station_base` plating.
local KINDS: { CatwalkKindSpec } = table.freeze({
    kind_spec(
        "iron",
        "Iron",
        "Iron (Open)",
        "catwalk_floor_iron",
        "catwalk_floor_iron_open",
        "catwalk_floor",
        "catwalk_floor_open",
        "catwalk_floor_iron",
        "catwalk_floor_grate",
        "catwalk_floor_iron_open",
        nil,
        "steel",
        16
    ),
    kind_spec(
        "smooth_iron",
        "Smooth Iron",
        "Smooth Iron (Open)",
        "catwalk_floor_smooth_iron",
        "catwalk_floor_smooth_iron_open",
        "catwalk_floor_smooth_iron",
        "catwalk_floor_smooth_iron_open",
        "catwalk_floor_smooth_iron",
        nil,
        "catwalk_floor_smooth_iron_open",
        nil,
        "steel",
        16
    ),
    kind_spec(
        "maintenance",
        "Maintenance",
        "Maintenance (Open)",
        "catwalk_floor_maintenance",
        "catwalk_floor_maintenance_open",
        "catwalk_floor_maintenance",
        "catwalk_floor_maintenance_open",
        "catwalk_floor_maint",
        "catwalk_floor_maint_overlay",
        "catwalk_floor_maint_open",
        "catwalk_floor_maint_open_overlay",
        "steel",
        16
    ),
    kind_spec(
        "titanium",
        "Titanium",
        "Titanium (Open)",
        "catwalk_floor_titanium",
        "catwalk_floor_titanium_open",
        "catwalk_floor_titanium",
        "catwalk_floor_titanium_open",
        "catwalk_floor_titanium",
        "catwalk_floor_grate",
        "catwalk_floor_titanium_open",
        nil,
        "titanium",
        12
    ),
})

local PAINTS: { CatwalkPaintSpec } = table.freeze({
    paint_spec("gray", "Gray", nil, paints.floor.gray),
    paint_spec("white", "White", paints.floor.white, paints.floor.white),
    paint_spec("dark", "Dark", paints.floor.dark, paints.floor.dark),
    paint_spec("titanium_white", "Titanium White", paints.floor.titanium_white, paints.floor.titanium_white),
    paint_spec("titanium_blue", "Titanium Blue", paints.floor.titanium_blue, paints.floor.titanium_blue),
})

local CLOSED_COMPONENTS: { string } = {}
local OPEN_COMPONENTS: { string } = {}
local ALL_COMPONENTS: { string } = {}
local CLOSED_SET: { [string]: boolean } = {}
local OPEN_SET: { [string]: boolean } = {}
local TOGGLE_TARGET: { [string]: string } = {}

for _, spec in KINDS do
    CLOSED_COMPONENTS[#CLOSED_COMPONENTS + 1] = spec.closed
    OPEN_COMPONENTS[#OPEN_COMPONENTS + 1] = spec.open
    ALL_COMPONENTS[#ALL_COMPONENTS + 1] = spec.closed
    ALL_COMPONENTS[#ALL_COMPONENTS + 1] = spec.open
    CLOSED_SET[spec.closed] = true
    OPEN_SET[spec.open] = true
    TOGGLE_TARGET[spec.closed] = spec.open
    TOGGLE_TARGET[spec.open] = spec.closed
end

table.freeze(CLOSED_COMPONENTS)
table.freeze(OPEN_COMPONENTS)
table.freeze(ALL_COMPONENTS)
table.freeze(CLOSED_SET)
table.freeze(OPEN_SET)
table.freeze(TOGGLE_TARGET)

catwalk_floor.KINDS = KINDS
catwalk_floor.PAINTS = PAINTS
catwalk_floor.CLOSED_COMPONENTS = CLOSED_COMPONENTS
catwalk_floor.OPEN_COMPONENTS = OPEN_COMPONENTS
catwalk_floor.ALL_COMPONENTS = ALL_COMPONENTS

-- Build the folded editor preset family under base preset `catwalk_floor`.
-- Omits directions and layer_modes so the flyout renders Kinds above Paints.
function catwalk_floor.presets(replace_components: { string }): { any }
    local out: { any } = {}
    for index, spec in KINDS do
        local is_base = index == 1
        local preset: { [string]: any } = {
            id = spec.preset_closed,
            label = if is_base then "Catwalk Floor" else "Catwalk Floor, " .. spec.label,
            category = "floors",
            replace_components = replace_components,
            components = {
                { component = "station_base" },
                { component = spec.closed },
            },
            kind_id = spec.id,
            kind_label = spec.label,
        }
        if is_base then
            preset.paints = PAINTS
        else
            preset.variant_of = "catwalk_floor"
        end
        out[#out + 1] = preset
    end
    for _, spec in KINDS do
        out[#out + 1] = {
            id = spec.preset_open,
            label = "Catwalk Floor, " .. spec.open_label,
            category = "floors",
            variant_of = "catwalk_floor",
            replace_components = replace_components,
            components = {
                { component = "station_base" },
                { component = spec.open },
            },
            kind_id = spec.id .. "_open",
            kind_label = spec.open_label,
        }
    end
    return out
end

function catwalk_floor.toggle_of(component_id: string): (string?, boolean)
    local paired = TOGGLE_TARGET[component_id]
    if paired == nil then
        return nil, false
    end
    return paired, CLOSED_SET[component_id] == true
end

function catwalk_floor.is_closed(component_id: string): boolean
    return CLOSED_SET[component_id] == true
end

function catwalk_floor.is_open(component_id: string): boolean
    return OPEN_SET[component_id] == true
end

function catwalk_floor.is_any(component_id: string): boolean
    return CLOSED_SET[component_id] == true or OPEN_SET[component_id] == true
end

local function component_selector(ids: { string }): action_rules.Selector
    local matches: { action_rules.Selector } = {}
    for _, id in ids do
        matches[#matches + 1] = action_rules.fact("target.component", id)
    end
    return { any = matches }
end

function catwalk_floor.closed_selector(): action_rules.Selector
    return component_selector(CLOSED_COMPONENTS)
end

function catwalk_floor.open_selector(): action_rules.Selector
    return component_selector(OPEN_COMPONENTS)
end

return table.freeze(catwalk_floor)
