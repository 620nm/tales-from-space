-- Channel names sorted for exact topology assertions and diagnostics.
local wire_tile = require("@helpers/wire_tile")

local conduit_channels = {}

-- Composition conduit and channel IDs are the wire's typed identity fields.
-- They follow the declaration order in content/compositions.luau.
local CONDUIT_IDS: {[string]: number} = { power = 0, pipe = 1 }
local CHANNEL_IDS: {[string]: {[string]: number}} = {
    power = { l1 = 0, l2 = 1, l3 = 2 },
    pipe = { l1 = 0, l2 = 1, l3 = 2, l4 = 3, l5 = 4 },
}

function conduit_channels.at(x: number, y: number, conduit: string): string
    local channels = t.conduit_channels(x, y, conduit)
    table.sort(channels)
    return table.concat(channels, ",")
end

function conduit_channels.target(
    x: number,
    y: number,
    conduit: string,
    channel: string,
    instance: number
): SpecActionTarget
    local target = {
        Conduit = {
            tile = wire_tile.at(x, y),
            conduit = assert(CONDUIT_IDS[conduit]),
            channel = assert(CHANNEL_IDS[conduit][channel]),
            instance = instance,
        },
    }
    -- The checked binding predates the conduit and channel identity fields.
    return target :: any
end

return conduit_channels
