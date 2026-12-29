-- Global color registry shared by game systems and department-coded assets.
-- Hexes cite ../tgstation and ../space-station-14 sources; change a value here
-- to repaint every consumer that references the department id.

local palette = {}

export type DepartmentId =
    "medical"
    | "science"
    | "engineering"
    | "cargo"
    | "security"
    | "service"
    | "ai"
    | "generic"

export type DepartmentColor = {
    read id: DepartmentId,
    read hex: string,
    read label_key: string,
}

export type SignalColors = {
    read cyan: string,
    read green: string,
    read yellow: string,
    read red: string,
}

local DEPARTMENT_ORDER: { DepartmentId } = {
    "medical",
    "science",
    "engineering",
    "cargo",
    "security",
    "service",
    "ai",
    "generic",
}
table.freeze(DEPARTMENT_ORDER)

local departments: { [string]: DepartmentColor } = {
    -- SS14 Resources/Prototypes/Catalog/departments.yml:63; tg departmental_techfab.dm:25
    medical = table.freeze({
        id = "medical" :: DepartmentId,
        hex = "#52B4E9",
        label_key = "lunatic/tfs:research.dept.medical",
    }),
    -- tg code/datums/departments.dm:158 (ui_color)
    science = table.freeze({
        id = "science" :: DepartmentId,
        hex = "#B333CC",
        label_key = "lunatic/tfs:research.dept.science",
    }),
    -- tg code/datums/departments.dm:122 (ui_color)
    engineering = table.freeze({
        id = "engineering" :: DepartmentId,
        hex = "#F26C0D",
        label_key = "lunatic/tfs:research.dept.engineering",
    }),
    -- tg code/modules/client/preferences.dm:191 (COLOR_JOB_CARGO_GENERIC)
    cargo = table.freeze({
        id = "cargo" :: DepartmentId,
        hex = "#824B32",
        label_key = "lunatic/tfs:research.dept.cargo",
    }),
    -- SS14 Resources/Prototypes/Catalog/departments.yml:86; tg departmental_techfab.dm:46
    security = table.freeze({
        id = "security" :: DepartmentId,
        hex = "#DE3A3A",
        label_key = "lunatic/tfs:research.dept.security",
    }),
    -- tg code/datums/departments.dm:189 (ui_color)
    service = table.freeze({
        id = "service" :: DepartmentId,
        hex = "#1FAD4E",
        label_key = "lunatic/tfs:research.dept.service",
    }),
    -- lunatic-sprites/samples/server-rack/6-layers/rig.py:21 (near tg COLOR_VERY_LIGHT_GRAY)
    ai = table.freeze({
        id = "ai" :: DepartmentId,
        hex = "#EEEEF2",
        label_key = "lunatic/tfs:research.dept.ai",
    }),
    -- tg code/datums/materials/basemats.dm:5 (Iron)
    generic = table.freeze({
        id = "generic" :: DepartmentId,
        hex = "#B6BEC2",
        label_key = "lunatic/tfs:research.dept.generic",
    }),
}
table.freeze(departments)

-- Research currency tokens that alias canonical department palette ids.
local DEPARTMENT_ALIASES: { [string]: DepartmentId } = {
    general = "generic" :: DepartmentId,
    supply = "cargo" :: DepartmentId,
}
table.freeze(DEPARTMENT_ALIASES)

local DEPARTMENT_HEXES: { [string]: string } = {}
for _, id in DEPARTMENT_ORDER do
    local entry = departments[id]
    if entry ~= nil then
        DEPARTMENT_HEXES[id] = entry.hex
    end
end
for alias, target in DEPARTMENT_ALIASES do
    local entry = departments[target]
    if entry ~= nil then
        DEPARTMENT_HEXES[alias] = entry.hex
    end
end
table.freeze(DEPARTMENT_HEXES)

-- Indicator swatches from docs/art-reference/palettes/tales-from-space.gpl Set 8.
local signals: SignalColors = table.freeze({
    cyan = "#00CCFF",
    green = "#50FF31",
    yellow = "#FFD60E",
    red = "#FF441B",
})

palette.DEPARTMENT_ORDER = DEPARTMENT_ORDER
palette.departments = departments
palette.signals = signals

local function resolve_department(id: string): DepartmentId
    if departments[id] ~= nil then
        return id :: DepartmentId
    end
    local aliased = DEPARTMENT_ALIASES[id]
    if aliased ~= nil then
        return aliased
    end
    return "generic" :: DepartmentId
end

function palette.department(id: string): DepartmentColor?
    return departments[id]
end

function palette.is_department(id: string): boolean
    return departments[id] ~= nil
end

-- Resolve a canonical department id or research alias (`general` -> `generic`,
-- `supply` -> `cargo`) to its canonical `DepartmentId`, defaulting to `"generic"`.
function palette.resolve_department(id: string): DepartmentId
    return resolve_department(id)
end

function palette.department_hex(id: string): string
    local hex = DEPARTMENT_HEXES[id]
    if hex ~= nil then
        return hex
    end
    return departments.generic.hex
end

-- Frozen map of every canonical department id and research alias -> hex string.
function palette.department_hexes(): { [string]: string }
    return DEPARTMENT_HEXES
end

return table.freeze(palette)
