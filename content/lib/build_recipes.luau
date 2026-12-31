-- Pack-owned construction recipe roster for buildable materials, matching the
-- `build` and `turf` rules declared under `content/structures/`.

-- Aims the product at a builder on an edge-adjacent tile. `rivals` are
-- prototypes that hold an edge by facing it; `taken` and `unaimed` are the
-- refusal message keys for a held edge and a builder on any other tile.
export type BuilderAim = { rivals: { string }, taken: string, unaimed: string }

export type BuildRecipe = {
    recipe: string,
    sprite: string,
    cost: number,
    secs: number,
    faces_builder: BuilderAim?,
    craft_item: string?,
    craft_yield: number?,
    craft_message: string?,
}

local build_recipes = {}

local EDGE_RIVALS: { string } = table.freeze({
    "windoor",
    "windoor_secure",
    "windoor_assembly",
    "windoor_assembly_anchored",
    "window",
    "window_reinforced",
    "window_lead",
    "window_reinforced_lead",
})

local WINDOW_AIM: BuilderAim = {
    rivals = EDGE_RIVALS,
    taken = "lunatic/tfs:lib.directional_window.edge_taken",
    unaimed = "lunatic/tfs:lib.directional_window.blocked",
}

local BY_MATERIAL: { [string]: { BuildRecipe } } = {
    metal = {
        { recipe = "girder", sprite = "girder", cost = 2, secs = 4.0 },
        {
            recipe = "machine_frame",
            sprite = "frame",
            cost = 5,
            secs = 8.0,
        },
        {
            recipe = "wall_frame",
            sprite = "wall_frame",
            cost = 2,
            secs = 4.0,
        },
        {
            recipe = "stationary_tank_frame",
            sprite = "stationary_tank_frame",
            cost = 4,
            secs = 1.0,
        },
        { recipe = "rack", sprite = "rack", cost = 1, secs = 5.0 },
        {
            recipe = "hazard_diamond",
            sprite = "nfpa_704_placard",
            cost = 1,
            secs = 2.0,
        },
    },
    rod = {
        { recipe = "grille", sprite = "grille", cost = 2, secs = 1.0 },
        {
            recipe = "table_frame",
            sprite = "table_frame",
            cost = 2,
            secs = 1.0,
        },
        { recipe = "lattice", sprite = "lattice-0", cost = 1, secs = 0.0 },
        { recipe = "plating", sprite = "plating", cost = 2, secs = 3.0 },
        -- tg rods.dm:12: 1 rod crafts 4 catwalk floor tiles.
        {
            recipe = "catwalk_tile",
            sprite = "catwalk_tile",
            cost = 1,
            secs = 0.0,
            craft_item = "catwalk_tile",
            craft_yield = 4,
            craft_message = "lunatic/tfs:lib.material_build.crafted_catwalk_tile",
        },
    },
    floor_tile = {
        { recipe = "space", sprite = "plating", cost = 1, secs = 1.5 },
        { recipe = "ground", sprite = "ground", cost = 1, secs = 1.5 },
        { recipe = "ice_floor", sprite = "ice_floor-0", cost = 1, secs = 1.5 },
        { recipe = "plating", sprite = "plating", cost = 1, secs = 0.5 },
        { recipe = "lattice", sprite = "lattice-0", cost = 1, secs = 0.0 },
        { recipe = "catwalk", sprite = "catwalk-0", cost = 1, secs = 0.0 },
    },
    -- tg glass.dm:12,93,153-156: directional windows take one sheet and 0.5 s;
    -- the windoor frame takes five sheets and no time. Both aim at the
    -- builder's edge (stack.dm:465-472) and refuse a held edge
    -- (glass.dm:154, stack.dm:542-543).
    glass = {
        {
            recipe = "window",
            sprite = "window_s",
            cost = 1,
            secs = 0.5,
            faces_builder = WINDOW_AIM,
        },
    },
    rglass = {
        {
            recipe = "windoor_assembly",
            sprite = "windoor_frame_left_s",
            cost = 5,
            secs = 0.0,
            faces_builder = {
                rivals = EDGE_RIVALS,
                taken = "lunatic/tfs:lib.windoor_assembly.edge_taken",
                unaimed = "lunatic/tfs:lib.windoor_assembly.blocked",
            },
        },
        {
            recipe = "window_reinforced",
            sprite = "rwindow_s",
            cost = 1,
            secs = 0.5,
            faces_builder = WINDOW_AIM,
        },
    },
    lead_glass = {
        {
            recipe = "window_lead",
            sprite = "window_lead_s",
            cost = 1,
            secs = 0.5,
            faces_builder = WINDOW_AIM,
        },
    },
    reinforced_lead_glass = {
        {
            recipe = "window_reinforced_lead",
            sprite = "window_reinforced_lead_s",
            cost = 1,
            secs = 0.5,
            faces_builder = WINDOW_AIM,
        },
    },
    scupper_fitting = {
        { recipe = "scupper", sprite = "scupper", cost = 1, secs = 2.0 },
    },
    airlock_button_fitting = {
        {
            recipe = "airlock_button",
            sprite = "airlock_button",
            cost = 1,
            secs = 2.0,
        },
    },
    belt_button_fitting = {
        {
            recipe = "belt_button",
            sprite = "airlock_button_off",
            cost = 1,
            secs = 2.0,
        },
    },
    air_sensor_fitting = {
        {
            recipe = "air_sensor",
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
    for _, row in list do
        if row.recipe == recipe_id then
            return true
        end
    end
    return false
end

return build_recipes
