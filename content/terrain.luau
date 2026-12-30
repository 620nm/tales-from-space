-- How a condensed phase of ground reads, and the covers a map lays on it
-- (the engine's docs/content-schema/terrain.md). A tile names a ground material, a
-- blend; the profile that blend gets says which substrate component a
-- tile over a block of it carries (`floor`), which matter look is drawn as
-- the face (`face`, in matter_appearances.luau) and how much darker that
-- floor's own picture shows at a shell's edge (`under_shade`).
--
-- 0.7 is the art's `silicate_low` over its `silicate` (#82402A over
-- #B85C3C in tools/art/terrestrial/schema_contract.py), so an edge pixel
-- reads as the ledge the art drew. A profile with no `face_tint` takes
-- its material's own color, so ice, basalt and soil read apart.
--
-- Liquid and ice fills start on the floor. Their depth sets the amount
-- of matter in the tile. The deepest liquid fill occupies 1.5 m of a 3 m
-- tile. Seas ignore differences under a millimeter and do not evaporate,
-- so still water can sleep. Clear liquids reveal the ground face.
local SEABED = "#CBB68C"
local HYDROCARBON_SEABED = "#2B201F"
-- Pale glacial ice blue (substances/water.luau `appearance.solid.tint`).
local ICE_WALL = "#D4EFF7"

return {
    defaults = { solid = "bare_ground", liquid = "deep_liquid" },
    max_liquid_fill_fraction = 0.5,
    wall_face = "rock_wall_shell",
    profiles = {
        {
            key = "bare_ground",
            phase = "solid",
            floor = "ground",
            face = "ground_shell",
            under_shade = 0.7,
            -- 1.0 m solid silicate ground block (2650 kg/m3, CRC Handbook).
            shielding = { { material = "rock", kg_per_m2 = 2650 } },
        },
        {
            key = "deep_liquid",
            phase = "liquid",
            floor = "ground",
            face = "ground_shell",
            face_tint = SEABED,
            fill = true,
            depth_m = 1.5,
            evaporation = 0,
            rest_head_m = 0.001,
            ideal = { half_life_s = 120 },
        },
        -- The sea's own shore: `deep_liquid` half a meter deep
        -- (blends/sea_shallows.luau).
        {
            key = "shallows",
            phase = "liquid",
            floor = "ground",
            face = "ground_shell",
            face_tint = SEABED,
            fill = true,
            depth_m = 0.5,
            evaporation = 0,
            rest_head_m = 0.001,
            ideal = { half_life_s = 120 },
        },
        {
            key = "still_liquid",
            phase = "liquid",
            floor = "ground",
            face = "ground_shell",
            face_tint = SEABED,
            fill = true,
            depth_m = 1,
            rest_head_m = 0.001,
        },
        -- Ice draws its own sheet, tinted by the ice itself.
        {
            key = "sheet_ice",
            phase = "solid",
            floor = "ice_floor",
            face = "ice_shell",
            wall_face = "ice_wall_shell",
            wall_face_tint = ICE_WALL,
            under_shade = 0.7,
            fill = true,
            depth_m = 1,
            evaporation = 0,
            -- 1.0 m solid glacial ice block (917 kg/m3, CRC Handbook).
            shielding = { { material = "water", kg_per_m2 = 917 } },
        },
        -- Ice as rock (blends/ice_bedrock.luau): the sheet's floor and face,
        -- with only air in the tile above the rock.
        {
            key = "ice_ground",
            phase = "solid",
            floor = "ice_floor",
            face = "ice_shell",
            wall_face = "ice_wall_shell",
            wall_face_tint = ICE_WALL,
            under_shade = 0.7,
            -- 1.0 m solid ice bedrock block (917 kg/m3, CRC Handbook).
            shielding = { { material = "water", kg_per_m2 = 917 } },
        },
        -- Black tholin slurry stains the exposed ice at the waterline.
        -- A standing pool recovers toward its fill after a spill.
        {
            key = "hydrocarbon_sea",
            phase = "liquid",
            floor = "ice_floor",
            face = "ice_shell",
            face_tint = HYDROCARBON_SEABED,
            wall_face = "ice_wall_shell",
            wall_face_tint = ICE_WALL,
            fill = true,
            depth_m = 1.5,
            evaporation = 0,
            rest_head_m = 0.001,
            ideal = { half_life_s = 120 },
        },
    },
    -- Plants a map lays on a column's surface tile (`ground.cover`): real
    -- dry plant matter in the tile's cell beside the air, drawn by the
    -- substance's own look and burnt by reactions/{grass,moss}_fire.luau.
    -- 300 g of grass a square meter, a temperate grassland's standing crop,
    -- and 200 g of moss (chosen figures): about a liter a tile at grass's
    -- 0.3 g/mL and moss's 0.2 (substances/plants/).
    covers = {
        {
            id = "grass",
            label = "lunatic/tfs:ground.cover.grass",
            substance = "grass:solid",
            kg_per_m2 = 0.3,
        },
        {
            id = "moss",
            label = "lunatic/tfs:ground.cover.moss",
            substance = "moss:solid",
            kg_per_m2 = 0.2,
        },
    },
    -- Blocks shorter than a tile, which a map's solid override lays
    -- (`Step("half")`). `half` is a table-high ledge: a body climbs onto it
    -- (lib/climbing.luau) and stands drawn 12 px up, tg's table
    -- (`tables_racks.dm:110` elevation `pixel_shift = 12`); its face is the
    -- stepped escarpment (`cliff_shell`, matter_appearances.luau).
    steps = {
        { id = "half", height = 0.5, face = "cliff_shell", elevation_px = 12 },
    },
    -- Where two grounds meet, the higher in `precedence` keeps its edge
    -- and draws over the lower, which runs flat to the seam: loose sand
    -- and soil over the hard grounds, ice bedrock lowest. An unlisted
    -- seabed takes the land's edge only where it meets a shore on the
    -- same level. Grass draws over moss (`looks`, matter_appearances.luau).
    -- Nothing is kept apart (`never`, `refused`).
    blending = {
        precedence = {
            "sand_ground",
            "soil_ground",
            "sheet_ice",
            "silica_ground",
            "basalt_ground",
            "ice_bedrock",
        },
        never = {},
        refused = {},
        looks = { "grass", "moss" },
    },
}
