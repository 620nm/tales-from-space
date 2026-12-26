-- Which side of a process machine is which. It has two pipe mouths, one at its
-- back and one at its front, and `inverted` makes the front one the inlet. Its
-- picture never turns, so only its texts and its pipe nuts say how it stands.
local pipe_sides = {}

export type Side = "north" | "east" | "south" | "west"

local OPPOSITE: { [Side]: Side } = table.freeze({
    north = "south", south = "north", east = "west", west = "east",
} :: { [Side]: Side })

-- The ends of the message keys `flow` answers.
pipe_sides.FLOWS = table.freeze({ "west_to_east", "east_to_west", "north_to_south", "south_to_north" })

function pipe_sides.back(machine: Handle): Side
    local facing = machine.facing
    return if facing == "north" or facing == "south" or facing == "west" then OPPOSITE[facing] else "west"
end

-- From the inlet's side to the outlet's, as in "west_to_east".
function pipe_sides.flow(machine: Handle, reversed: boolean): string
    local back = pipe_sides.back(machine)
    local front = OPPOSITE[back]
    return if reversed then front .. "_to_" .. back else back .. "_to_" .. front
end

-- The west and east pipe nuts, in that order. A vertical pair has neither.
function pipe_sides.horizontal(back: Side, back_joined: boolean, front_joined: boolean): (boolean, boolean)
    if back == "west" then
        return back_joined, front_joined
    elseif back == "east" then
        return front_joined, back_joined
    end
    return false, false
end

return table.freeze(pipe_sides)
