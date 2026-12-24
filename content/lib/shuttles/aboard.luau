-- What scripts remember about the tiles of a ship, moved along with it. The engine
-- carries all that stands or lies aboard, and the place a waiting task acts
-- from. A tile a script keeps in a table of its own still names the old place.
local berths = require("@lib/shuttles/berths")
local bloodshed = require("@lib/bloodshed")
local ignition = require("@lib/ignition")

local aboard = {}

-- Call in the tick the ship has moved, before anything of these runs again.
function aboard.carry(hull: berths.Hull, from: berths.Frame, to: berths.Frame): ()
    local function moved(at: TileAddress): TileAddress?
        return berths.carry(hull, from, to, at)
    end
    ignition.carry(moved)
    bloodshed.carry(moved)
end

return table.freeze(aboard)
