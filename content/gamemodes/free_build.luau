local afterlife = require("@lib/rounds/afterlife")
local brace = require("@lib/brace")
local dead_chat = require("@lib/rounds/dead_chat")
local death_view = require("@lib/rounds/death_view")
local level_crossing = require("@lib/level_crossing")
local map_boot = require("@lib/map_boot")
local map_markers = require("@lib/map_markers")
local observe = require("@lib/observation/observe")
local playtest_entry = require("@lib/rounds/playtest_entry")
local respawn = require("@lib/rounds/respawn")
local shift = require("@lib/shift")
local vending = require("@lib/vending")

-- Development construction playground: a connection owns one disposable
-- body and supplies never run out.
--
-- The shift is the same hour the station gets. A sandbox whose map never
-- refreshed would be a sandbox nobody could reset, and a mode whose
-- rules were an exception to the pack's would be a second answer to when
-- a round ends (`content/lib/shift.luau`).
local shift_rules = {
    shift_minutes = 60,
    grace_seconds = 30,
    -- Seconds of shift REMAINING at each warning.
    warnings = { 600, 300, 60 },
    announcer = "Charter Command",
    channel = "Common",
}

local content = {
    id = "free_build",
    name = "Free Build",
    -- A map posted for a playtest boots into this one: a mapper wants
    -- to walk the station they just drew with the tools to poke at it,
    -- not to queue at a job board for a shift they are not playing.
    playtest = true,
    rules = {
        bodies = "connection",
        -- What every crew body spawned under this mode wears
        -- (docs/BIOLOGY.md §1). A job may name its own instead;
        -- without either there would be nothing to spawn.
        body = "human",
        line_routing = dead_chat.line_routing,
        shift = shift_rules,
        -- Nobody picks a job here, so the sandbox body is issued the
        -- Station Engineer's standard kit — jumpsuit, ID, stocked
        -- toolbelt, metal and tiles. It is the gear, not the job: no
        -- slot is taken and the crew manifest is unchanged. Somebody
        -- who spawns to build should already be holding the tools.
        kit = "engineer",
        -- The space choices are cold vacuum or microgravity; a sandbox
        -- that came out sunward some days and not others would make every
        -- temperature reading in it a question about the weather.
        environment = {
            rolls = {
                { id = "dead_space", weight = 1 },
                { id = "microgravity", weight = 1 },
                -- The grounds stand in only when no space sky fits the map
                -- (a terrestrial kind, or a need such as `gravity`); a map
                -- picks one by its surface temperature (200 K is the icy
                -- world with the toxic sky).
                { id = "cold_outdoors", weight = 1, fallback = true },
                { id = "warm_outdoors", weight = 1, fallback = true },
                { id = "cryo_hydrocarbon", weight = 1, fallback = true },
            },
        },
    },
}

-- The mode loader reads the rules and their shared pure data without `sim`;
-- behavior registration stays behind the guard.
if sim ~= nil then
    shift.validate(content.id, shift_rules)

    local behavior = sim.define("behavior", "lunatic/tfs:free_build_shift", {
        prototype = content.id,
    })

    map_boot.install(behavior)
    level_crossing.install(behavior)
    brace.install(behavior)
    -- Staff with Control step out into an observer and back.
    observe.install(behavior)
    dead_chat.install(behavior)
    death_view.install(behavior)
    -- The mode's own body and kit, as whoever connects gets them.
    afterlife.install(behavior, { plan = content.rules.body, kit = content.rules.kit, role = "builder" })
    respawn.install(behavior, "uncontrollable")
    -- A playtester drops in jobless: the mode's kit above issues
    -- the engineer kit, which is the gear, not the job.
    playtest_entry.install(behavior, nil)

    local function spawn_player(ev: RoundSpawnPayload)
        return map_markers.player_spawn(ev, "builder")
    end

    behavior:handle("round.bootstrap", { kind = "react" }, function()
        vending.set_infinite_stock(true)
        map_markers.on_round_bootstrap()
    end)
    behavior:handle("round.spawn", { kind = "transform", route = "lifecycle" }, spawn_player)
    behavior:handle("map.validate", { kind = "transform", route = "lifecycle" }, map_markers.validate_map)
    behavior:handle("round.start", { kind = "react" }, function()
        vending.set_infinite_stock(true)
        shift.on_start(shift_rules)
    end)

    behavior:handle("round.end", { kind = "react" }, function()
        vending.set_infinite_stock(false)
        shift.on_end(shift_rules)
        map_markers.on_round_end()
    end)
end

return content
