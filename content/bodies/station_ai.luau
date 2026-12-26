-- A fixed silicon core stays behind during deployment.
-- tgstation code/modules/mob/living/silicon/ai/ai.dm:12-64,998-1044.
local content = {
    id = "station_ai",
    lens = "sensor",
    entity_class = "outfitted",
    visual_layer = "standing_mob",
    name = "station AI core",
    sprite = "programming_terminal",
    playable = true,
    crossing = "walk",
    occupancy = { "mob" },
    targetable = { "attack", "throw_hit", "fragment_hit", "interact" },
    mass = false,
    max_health = 100,
    tags = { "lunatic/tfs:silicon" },
    thresholds = {
        { id = "crit", property = "health", at_most = 0 },
        { id = "dead", property = "health", at_most = -1 },
    },
    incapacitated_while = { "crit" },
    capacities = {
        consciousness = { role = "consciousness", formula = { "const", 1 } },
        sight = { role = "sight", formula = { "cap", "consciousness" } },
        hearing = { role = "hearing", formula = { "cap", "consciousness" } },
        speech = { role = "speech", formula = { "cap", "consciousness" } },
    },
}

if sim ~= nil then
    local join_board = require("@lib/crew/join_board")
    local station_ai_console = require("@lib/station_ai/console")

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    local fixed = { canceled = true }
    behavior:handle("move.cross", { kind = "veto" }, function(_ev: MoveCrossPayload)
        return fixed
    end)
    join_board.install_body(behavior)
    station_ai_console.install(behavior)
end

return content
