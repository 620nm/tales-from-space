-- The quenched gravity battery wreck: the ruptured 3x3 casing left behind
-- after a superconducting magnet quench (`lib/power/grav_quench.luau`).
--
-- Shares the intact battery's 3x3 footprint and four cardinal facings so
-- `grav_smes` transitions into it preserving orientation. Declares no
-- `structural_response` so the quench blast wave does not obliterate its
-- own wreckage, and `occupancy = { "machine" }` lets blast waves pass.
local FACINGS = { "south", "west", "north", "east" }

local footprint: { { at: { number } } } = {}
for row = 0, 2 do
    for column = 0, 2 do
        footprint[row * 3 + column + 1] = { at = { column - 1, row - 1 } }
    end
end

local base_cells: { string } = {}
for row = 0, 2 do
    for column = 0, 2 do
        base_cells[row * 3 + column + 1] = `grav_smes_wreck_{row}_{column}`
    end
end

local function every_way(cells: { string }): { [string]: { string } }
    local rows: { [string]: { string } } = {}
    for quarters, facing in FACINGS do
        local row: { string } = table.create(#cells, "")
        for index, cell in footprint do
            local x, y = cell.at[1], cell.at[2]
            for _ = 2, quarters do
                x, y = -y, x
            end
            row[index] = cells[(y + 1) * 3 + x + 2]
        end
        rows[facing] = row
    end
    return rows
end

return {
    id = "grav_smes_wreck",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.grav_smes_wreck.name",
    name = "quenched gravity battery wreck",
    sprite = "grav_smes_wreck_1_1",
    occupancy = { "machine" },
    category = "power",
    examine = {
        flavor = "Ruptured supermagnet rings and frost-scorched casing around a blown cryostat.",
    },
    footprint = footprint,
    facings = FACINGS,
    states = { "wreck" },
    state_sprites = {
        wreck = every_way(base_cells),
    },
}
