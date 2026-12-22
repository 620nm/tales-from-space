-- Stationary machinery on the supply shuttle. The design owns the placement
-- and direction, including after a turn in the map editor.
local shuttle_part = {}

function shuttle_part.create(id: string, name: string, occupancy: { string }, layer: string): { [string]: unknown }
    return {
        id = id,
        name = name,
        name_label = "lunatic/tfs:entity." .. id .. ".name",
        entity_class = "installed",
        visual_layer = layer,
        occupancy = occupancy,
        sprite = id .. "_s",
        states = { "idle" },
        facings = { "south", "north", "east", "west" },
        facing_sprites = {
            idle = {
                south = id .. "_s",
                north = id .. "_n",
                east = id .. "_e",
                west = id .. "_w",
            },
        },
    }
end

return shuttle_part
