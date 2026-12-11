-- Pack-owned construction recipe roster for buildable materials, matching the
-- `build` and `turf` rules declared under `content/structures/`.

export type BuildRecipe = {
    recipe: string,
    label: string,
    sprite: string,
    cost: number,
    secs: number,
}

local build_recipes = {}

local BY_MATERIAL: { [string]: { BuildRecipe } } = {
    metal = {
        { recipe = "girder", label = "girder", sprite = "girder", cost = 2, secs = 4.0 },
        {
            recipe = "machine_frame",
            label = "machine frame",
            sprite = "frame",
            cost = 5,
            secs = 8.0,
        },
        {
            recipe = "wall_frame",
            label = "wall frame",
            sprite = "wall_frame",
            cost = 2,
            secs = 4.0,
        },
        {
            recipe = "stationary_tank_frame",
            label = "tank frame",
            sprite = "stationary_tank_frame",
            cost = 4,
            secs = 1.0,
        },
        { recipe = "rack", label = "rack", sprite = "rack", cost = 1, secs = 5.0 },
        {
            recipe = "hazard_diamond",
            label = "hazard diamond",
            sprite = "nfpa_704_placard",
            cost = 1,
            secs = 2.0,
        },
    },
    rod = {
        { recipe = "grille", label = "grille", sprite = "grille", cost = 2, secs = 1.0 },
        {
            recipe = "table_frame",
            label = "table frame",
            sprite = "table_frame",
            cost = 2,
            secs = 1.0,
        },
        { recipe = "lattice", label = "lattice", sprite = "lattice-0", cost = 1, secs = 0.0 },
        { recipe = "plating", label = "plating", sprite = "plating", cost = 2, secs = 3.0 },
    },
    floor_tile = {
        { recipe = "space", label = "space", sprite = "plating", cost = 1, secs = 1.5 },
        { recipe = "ground", label = "ground", sprite = "ground", cost = 1, secs = 1.5 },
        { recipe = "ice_floor", label = "ice sheet", sprite = "ice_floor-0", cost = 1, secs = 1.5 },
        { recipe = "plating", label = "plating", sprite = "plating", cost = 1, secs = 0.5 },
        { recipe = "lattice", label = "lattice", sprite = "lattice-0", cost = 1, secs = 0.0 },
        { recipe = "catwalk", label = "catwalk", sprite = "catwalk-0", cost = 1, secs = 0.0 },
    },
    scupper_fitting = {
        { recipe = "scupper", label = "scupper", sprite = "scupper", cost = 1, secs = 2.0 },
    },
    airlock_button_fitting = {
        {
            recipe = "airlock_button",
            label = "button",
            sprite = "airlock_button",
            cost = 1,
            secs = 2.0,
        },
    },
    air_sensor_fitting = {
        {
            recipe = "air_sensor",
            label = "air sensor",
            sprite = "airlock_button",
            cost = 1,
            secs = 2.0,
        },
    },
}

build_recipes.BY_MATERIAL = BY_MATERIAL

function build_recipes.for_material(material_id: string): { BuildRecipe }?
    return BY_MATERIAL[material_id]
end

function build_recipes.has_recipe(material_id: string, recipe_id: string): boolean
    local list = BY_MATERIAL[material_id]
    if list == nil then
        return false
    end
    for _, row in ipairs(list) do
        if row.recipe == recipe_id then
            return true
        end
    end
    return false
end

return build_recipes
