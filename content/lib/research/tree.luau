-- Station research currencies, first station unlock tree (`lunatic/tfs:research.station`),
-- and department-to-palette color mapping shared by core, console, and Wave-6 modules.
local palette = require("@lib/colors/palette")
local tuning = require("@lib/research/tuning")

local tree = {}

export type DepartmentKey = tuning.DepartmentKey

export type CurrencyPaletteRow = {
    read id: string,
    read department: DepartmentKey,
    read palette_id: palette.DepartmentId,
    read hex: string,
    read label_key: string,
}

tree.TREE_ID = tuning.TREE_ID
tree.VERSION = tuning.TREE_VERSION
tree.VIEWER_PERSPECTIVE = tuning.VIEWER_PERSPECTIVE
tree.CURRENCIES = tuning.CURRENCY_LIST
tree.CURRENCY_IDS = tuning.CURRENCY_IDS
tree.CURRENCY_ORDER = tuning.CURRENCY_ORDER

local PALETTE_MAP: { [string]: palette.DepartmentId } = {
    general = "generic" :: palette.DepartmentId,
    engineering = "engineering" :: palette.DepartmentId,
    medical = "medical" :: palette.DepartmentId,
    security = "security" :: palette.DepartmentId,
    supply = "cargo" :: palette.DepartmentId,
    science = "science" :: palette.DepartmentId,
}
table.freeze(PALETTE_MAP)

local CURRENCY_TO_DEPT: { [string]: DepartmentKey } = {}
local NODE_SET: { [string]: boolean } = {}
local NODE_LABEL_KEYS: { [string]: string } = {}
local NODE_ID_LIST: { string } = {}
local CURRENCY_PALETTE: { CurrencyPaletteRow } = {}
local PALETTE_HEX_BY_DEPT: { [string]: string } = {}

for _, dept in tuning.CURRENCY_ORDER do
    local cid = tuning.CURRENCY_IDS[dept]
    local pal_id = PALETTE_MAP[dept] or ("generic" :: palette.DepartmentId)
    local hex = palette.department_hex(pal_id)
    CURRENCY_TO_DEPT[cid] = dept
    PALETTE_HEX_BY_DEPT[dept] = hex
    local row: CurrencyPaletteRow = {
        id = cid,
        department = dept,
        palette_id = pal_id,
        hex = hex,
        label_key = tuning.CURRENCY_LABEL_KEYS[dept],
    }
    CURRENCY_PALETTE[#CURRENCY_PALETTE + 1] = table.freeze(row)
end
table.freeze(CURRENCY_TO_DEPT)
table.freeze(CURRENCY_PALETTE)
table.freeze(PALETTE_HEX_BY_DEPT)

for _, node in tuning.NODES do
    NODE_SET[node.id] = true
    NODE_LABEL_KEYS[node.id] = node.label_key
    NODE_ID_LIST[#NODE_ID_LIST + 1] = node.id
end
table.freeze(NODE_SET)
table.freeze(NODE_LABEL_KEYS)
table.freeze(NODE_ID_LIST)

local defined = false
local messages_defined = false

-- Map a research department token (`general`, `supply`, etc.) onto its palette id.
function tree.palette_id(dept: string): palette.DepartmentId
    local mapped = PALETTE_MAP[dept]
    if mapped ~= nil then
        return mapped
    end
    return "generic" :: palette.DepartmentId
end

-- Department hex token sourced from `content/lib/colors/palette.luau`.
function tree.department_hex(dept: string): string
    local hex = PALETTE_HEX_BY_DEPT[dept]
    if hex ~= nil then
        return hex
    end
    return palette.department_hex(tree.palette_id(dept))
end

-- Hex color for a full currency id (`lunatic/tfs:research.pts.*`).
function tree.currency_hex(currency_id: string): string
    local dept = CURRENCY_TO_DEPT[currency_id]
    if dept ~= nil then
        return PALETTE_HEX_BY_DEPT[dept]
    end
    return palette.department_hex("generic")
end

-- Full currency id for a research department key, or nil if unknown.
function tree.currency_id(dept: string): string?
    return tuning.CURRENCY_IDS[dept]
end

-- Frozen ordered currency palette rows for UI documents.
function tree.currency_palette(): { CurrencyPaletteRow }
    return CURRENCY_PALETTE
end

-- Frozen map of department name -> hex color for compact console views.
function tree.palette_hexes(): { [string]: string }
    return PALETTE_HEX_BY_DEPT
end

function tree.has_node(node_id: string): boolean
    return NODE_SET[node_id] == true
end

function tree.node_label_key(node_id: string): string?
    return NODE_LABEL_KEYS[node_id]
end

function tree.node_ids(): { string }
    return NODE_ID_LIST
end

-- Declare shared research refusal message keys once at round load.
function tree.define_messages(): ()
    if messages_defined then
        return
    end
    messages_defined = true
    for _, key in tuning.MESSAGE_KEYS do
        sim.define("message", key, { placeholders = {} })
    end
end

-- Declare the six station research currencies and the station unlock tree.
function tree.define(): ()
    tree.define_messages()
    if defined then
        return
    end
    defined = true
    for _, dept in tuning.CURRENCY_ORDER do
        sim.define("currency", tuning.CURRENCY_IDS[dept], {
            label_key = tuning.CURRENCY_LABEL_KEYS[dept],
            max_balance = tuning.MAX_BALANCE,
        })
    end
    sim.define("unlock_tree", tuning.TREE_ID, {
        version = tuning.TREE_VERSION,
        carrier_kind = "entity",
        default_perspective = tuning.VIEWER_PERSPECTIVE,
        perspectives = {
            {
                id = tuning.VIEWER_PERSPECTIVE,
                owner_only = false,
                secret = false,
                default_visibility = "full",
                visible_currencies = tuning.CURRENCY_LIST,
                show_affordable = true,
            },
        },
        groups = {
            {
                id = tuning.CHOICE_GROUP_ID,
                min = tuning.CHOICE_GROUP_MIN,
                max = tuning.CHOICE_GROUP_MAX,
                members = tuning.CHOICE_GROUP_MEMBERS,
            },
        },
        nodes = tuning.NODES,
    })
end

return table.freeze(tree)
