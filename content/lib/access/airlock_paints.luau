-- Shared airlock paint families, structure paint rows, editor preview rules,
-- and multi-axis editor presets across all 30 tgstation airlock liveries.
local airlock_paints = {}

export type AirlockFamily = {
    read paint: string,
    read label: string,
    read door: string,
    read bolt: string,
    read solid_only: boolean?,
}

export type AirlockPaintRow = {
    id: string,
    closed_occupancy: { string }?,
    closed: string,
    lamps: { bolted: string },
    open: string,
    opening: string,
    closing: string,
}

export type AirlockWhen = { paint: string?, open: boolean?, bolted: boolean? }
export type AirlockPreviewRule = { when: AirlockWhen?, layers: { string }, direction: string? }
export type AirlockPreset = {
    id: string,
    label: string,
    kind_id: string?,
    kind_label: string?,
    paint_id: string?,
    paint_label: string?,
    properties: { [string]: boolean | number | string },
}

local function family(
    paint: string,
    label: string,
    door: string,
    bolt: string,
    solid_only: boolean?
): AirlockFamily
    return table.freeze({
        paint = paint,
        label = label,
        door = door,
        bolt = bolt,
        solid_only = solid_only,
    })
end

local FAMILIES: { AirlockFamily } = table.freeze({
    family("public", "Standard", "door", "door_bolt_lights", nil),
    family("interior", "Interior", "door_int", "door_int_bolt_lights", nil),
    family("engineering", "Engineering", "door_eng", "door_bolt_lights", nil),
    family("atmos", "Atmospherics", "door_atmos", "door_bolt_lights", nil),
    family("command", "Command", "door_command", "door_bolt_lights", nil),
    family("security", "Security", "door_security", "door_bolt_lights", nil),
    family("medical", "Medical", "door_medical", "door_bolt_lights", nil),
    family("virology", "Virology", "door_virology", "door_bolt_lights", nil),
    family("research", "Research", "door_research", "door_bolt_lights", nil),
    family("science", "Science", "door_science", "door_bolt_lights", nil),
    family("hydroponics", "Hydroponics", "door_hydroponics", "door_bolt_lights", nil),
    family("mining", "Mining", "door_mining", "door_bolt_lights", nil),
    family("maintenance", "Maintenance", "door_maintenance", "door_bolt_lights", nil),
    family("maintenance_external", "External Maint", "door_maintenance_external", "door_bolt_lights", nil),
    family("external", "External", "door_external", "door_external_bolt_lights", nil),
    family("titanium", "Titanium", "door_titanium", "door_titanium_bolt_lights", nil),
    family("freezer", "Freezer", "door_freezer", "door_bolt_lights", true),
    family("gold", "Gold", "door_gold", "door_bolt_lights", nil),
    family("silver", "Silver", "door_silver", "door_bolt_lights", nil),
    family("diamond", "Diamond", "door_diamond", "door_bolt_lights", nil),
    family("uranium", "Uranium", "door_uranium", "door_bolt_lights", nil),
    family("plasma", "Plasma", "door_plasma", "door_bolt_lights", nil),
    family("bananium", "Bananium", "door_bananium", "door_bolt_lights", nil),
    family("sandstone", "Sandstone", "door_sandstone", "door_bolt_lights", nil),
    family("wood", "Wood", "door_wood", "door_bolt_lights", nil),
    family("centcom", "CentCom", "door_centcom", "door_centcom_bolt_lights", true),
    family("vault", "Vault", "door_vault", "door_vault_bolt_lights", true),
    family("highsec", "High Security", "door_highsec", "door_highsec_bolt_lights", true),
    family("hatch", "Airtight Hatch", "door_hatch", "door_hatch_bolt_lights", true),
    family("maintenance_hatch", "Maint Hatch", "door_maintenance_hatch", "door_hatch_bolt_lights", true),
})

airlock_paints.FAMILIES = FAMILIES

function airlock_paints.paint_ids(): { string }
    local out: { string } = {}
    for _, row in FAMILIES do
        out[#out + 1] = row.paint
        if not row.solid_only then
            out[#out + 1] = row.paint .. "_glass"
        end
    end
    return out
end

function airlock_paints.structure_paints(): { AirlockPaintRow }
    local out: { AirlockPaintRow } = {}
    for _, row in FAMILIES do
        out[#out + 1] = {
            id = row.paint,
            closed = row.door,
            lamps = { bolted = row.bolt },
            open = row.door .. "_open",
            opening = row.door .. "_opening",
            closing = row.door .. "_closing",
        }
        if not row.solid_only then
            out[#out + 1] = {
                id = row.paint .. "_glass",
                closed_occupancy = { "glass" },
                closed = row.door .. "_glass",
                lamps = { bolted = row.bolt },
                open = row.door .. "_glass_open",
                opening = row.door .. "_glass_opening",
                closing = row.door .. "_glass_closing",
            }
        end
    end
    return out
end

-- First match wins, so open and bolted rules lead each family.
function airlock_paints.editor_previews(): { AirlockPreviewRule }
    local out: { AirlockPreviewRule } = {}
    for _, row in FAMILIES do
        local door = row.door
        local paint = row.paint
        if not row.solid_only then
            local glass_paint = paint .. "_glass"
            out[#out + 1] = { when = { paint = glass_paint, open = true }, layers = { door .. "_glass_open" } }
            out[#out + 1] = { when = { paint = glass_paint, bolted = true }, layers = { door .. "_glass", row.bolt } }
            out[#out + 1] = { when = { paint = glass_paint }, layers = { door .. "_glass" } }
        end
        out[#out + 1] = { when = { paint = paint, open = true }, layers = { door .. "_open" } }
        out[#out + 1] = { when = { paint = paint, bolted = true }, layers = { door, row.bolt } }
        out[#out + 1] = { when = { paint = paint }, layers = { door } }
    end
    return out
end

function airlock_paints.editor_presets(): { AirlockPreset }
    local out: { AirlockPreset } = {}
    for _, row in FAMILIES do
        local props: { [string]: boolean | number | string } = { paint = row.paint }
        out[#out + 1] = {
            id = row.paint,
            label = row.label,
            kind_id = "full",
            kind_label = "Full-Frame",
            paint_id = row.paint,
            paint_label = row.label,
            properties = props,
        }
        if not row.solid_only then
            local glass_paint = row.paint .. "_glass"
            local glass_props: { [string]: boolean | number | string } = { paint = glass_paint }
            out[#out + 1] = {
                id = glass_paint,
                label = row.label .. " (Glass)",
                kind_id = "glass",
                kind_label = "Glass-Frame",
                paint_id = row.paint,
                paint_label = row.label,
                properties = glass_props,
            }
        end
    end
    return out
end

return airlock_paints
