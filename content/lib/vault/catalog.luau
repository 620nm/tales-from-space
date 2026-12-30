-- The fitted key selects one department's shelf of single-item designs.
local catalog = {}

export type Recipe = { id: string, sprite: string, material: string, cost: number }

-- Costs are whole sheets. No design produces a sheet or recyclable scrap.
local DESIGNS: { [string]: { Recipe } } = {
    engineering = {
        { id = "wrench", sprite = "wrench", material = "metal", cost = 2 },
        { id = "multitool", sprite = "multitool", material = "plasteel", cost = 3 },
        { id = "part_replacer", sprite = "part_replacer", material = "metal", cost = 12 },
    },
    medical = {
        { id = "scalpel", sprite = "scalpel", material = "titanium", cost = 1 },
        { id = "syringe", sprite = "syringe", material = "plastic_sheet", cost = 1 },
        { id = "health_analyzer", sprite = "health_analyzer", material = "glass", cost = 3 },
    },
    security = {
        { id = "crowbar", sprite = "crowbar", material = "metal", cost = 2 },
        { id = "wirecutters", sprite = "wirecutters", material = "plasteel", cost = 2 },
        { id = "breath_mask", sprite = "breath_mask", material = "plastic_sheet", cost = 2 },
    },
    command = {
        { id = "four_color_pen", sprite = "four_color_pen", material = "plastic_sheet", cost = 1 },
        { id = "floppy_disk", sprite = "floppy_disk", material = "plastic_sheet", cost = 2 },
        { id = "headset", sprite = "headset", material = "metal", cost = 3 },
    },
}
local EMPTY: { Recipe } = {}
local KEYS: { [string]: string } = {}
for department, recipes in DESIGNS do
    KEYS["encryption_key." .. department] = department
    for _, recipe in recipes do
        table.freeze(recipe)
    end
    table.freeze(recipes)
end
table.freeze(DESIGNS)
table.freeze(EMPTY)
table.freeze(KEYS)

function catalog.department(machine: Handle): string?
    if not machine.alive or (machine.base or machine.prototype) ~= "department_lathe" then
        return nil
    end
    local parts = machine.components
    if parts ~= nil then
        for _, part in parts do
            if part.kind == "encryption" then
                return KEYS[part.item]
            end
        end
    end
    return nil
end

function catalog.list(machine: Handle): { Recipe }
    local department = catalog.department(machine)
    return if department then DESIGNS[department] else EMPTY
end

function catalog.get(machine: Handle, id: string): Recipe?
    for _, recipe in catalog.list(machine) do
        if recipe.id == id then
            return recipe
        end
    end
    return nil
end

return catalog
