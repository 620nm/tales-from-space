local admission_record = require("@lib/crew/admission_record")
local afterlife = require("@lib/rounds/afterlife")
local brace = require("@lib/brace")
local dead_chat = require("@lib/rounds/dead_chat")
local death_view = require("@lib/rounds/death_view")
local join_board = require("@lib/crew/join_board")
local level_crossing = require("@lib/level_crossing")
local map_boot = require("@lib/map_boot")
local map_markers = require("@lib/map_markers")
local observe = require("@lib/observation/observe")
local playtest_entry = require("@lib/rounds/playtest_entry")
local respawn = require("@lib/rounds/respawn")
local shift = require("@lib/shift")
local station_ai = require("@lib/station_ai/console")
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
        -- Builders receive the Station Engineer's tools without a role
        -- claim. A job selected for Playtest supplies its own kit.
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

    admission_record.install(behavior)
    map_boot.install(behavior)
    level_crossing.install(behavior)
    brace.install(behavior)
    -- Staff with Control step out into an observer and back.
    observe.install(behavior)
    dead_chat.install(behavior)
    death_view.install(behavior)
    -- The mode's own body and kit, as whoever connects gets them.
    afterlife.install(behavior, { plan = content.rules.body, kit = content.rules.kit, role = "builder" })
    respawn.install(behavior, "uncontrollable", function()
        return map_markers.can_respawn("builder")
    end)
    -- Track selected jobs without opening the crew screen.
    join_board.install_roles(behavior)
    station_ai.install_mode(behavior)
    playtest_entry.install(behavior, nil)

    local function spawn_player(ev: RoundSpawnPayload): { at: TileAddress? }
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
        join_board.on_round_end()
        map_markers.on_round_end()
    end)
end

return content
