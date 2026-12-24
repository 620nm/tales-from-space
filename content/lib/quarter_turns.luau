-- A compass direction or a step after quarter turns clockwise, for whatever a
-- script remembers of a deck that lands facing another way. The engine turns
-- all it knows itself: facings, mounts, drifts and flights.
local quarter_turns = {}

local COMPASS: { string } = table.freeze({ "north", "east", "south", "west" })

-- `direction` turned; a word that is no compass direction comes back as it is.
function quarter_turns.compass(direction: string, quarters: number): string
    local index = table.find(COMPASS, direction)
    return if index then COMPASS[(index - 1 + quarters) % 4 + 1] else direction
end

function quarter_turns.step(x: number, y: number, quarters: number): (number, number)
    for _ = 1, quarters % 4 do
        x, y = -y, x
    end
    return x, y
end

return table.freeze(quarter_turns)
