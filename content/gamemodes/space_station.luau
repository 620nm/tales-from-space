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
local preparation = require("@lib/preparation")
local respawn = require("@lib/rounds/respawn")
local shift = require("@lib/shift")
local station_ai = require("@lib/station_ai/console")
local vending = require("@lib/vending")

-- The full station round: persistent characters, finite supplies, and an
-- hour on the clock. A crewman the pack calls dead may leave the body
-- behind and return to the job board as somebody new; the corpse stays
-- where it fell for whoever finds it.
--
-- The shift itself is `content/lib/shift.luau` -- which second a warning
-- goes out on, when the round is asked to end. This file declares the
-- numbers and binds the two handlers to the mode.
local shift_rules = {
    shift_minutes = 60,
    -- How long the world keeps ticking after `round.end` publishes, so
    -- the closing line lands before the map is replaced.
    grace_seconds = 30,
    -- Seconds of shift REMAINING at each warning.
    warnings = { 600, 300, 60 },
    announcer = "Charter Command",
    channel = "Common",
}

local content = {
    id = "space_station",
    name = "Space Station",
    default = true,
    rules = {
        bodies = "persistent",
        body = "human",
        line_routing = dead_chat.line_routing,
        preparation = {
            countdown_seconds = 120,
        },
        -- Plain pack data. The native mode loader reads the mode rules,
        -- including preparation; `shift` remains pack policy read by this
        -- file and `lib/shift.luau`.
        shift = shift_rules,
        environment = {
            rolls = {
                { id = "dead_space", weight = 4 },
                { id = "orbit", weight = 3 },
                { id = "sunward", weight = 1 },
                { id = "microgravity", weight = 1 },
                -- The grounds stand in only when no space sky fits the map
                -- (a terrestrial kind, or a need such as `gravity`); a map
                -- picks the warm one by its surface temperature.
                { id = "cold_outdoors", weight = 1, fallback = true },
                { id = "warm_outdoors", weight = 1, fallback = true },
                -- For the map that asks for 200 K by its surface temperature.
                -- The weight keeps it off every map that names none.
                { id = "cryo_hydrocarbon", weight = 1e-9, fallback = true },
            },
        },
    },
}

-- The mode loader reads the rules and their shared pure data without `sim`;
-- behavior registration stays behind the guard. Under the script host the
-- check runs at definition time, so a bad number fails `--load-only`.
if sim ~= nil then
    shift.validate(content.id, shift_rules)

    local behavior = sim.define("behavior", "lunatic/tfs:space_station_shift", {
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
    afterlife.install(behavior, "board")
    respawn.install(behavior, "inanimate")
    join_board.install(behavior)
    station_ai.install_mode(behavior)
    -- A playtester drops in as an assistant under a generated name:
    -- a playtest has no draft or ranked jobs to honor.
    playtest_entry.install(behavior, "assistant")

    local function spawn_player(ev: RoundSpawnPayload)
        local answer = map_markers.player_spawn(ev, "crew")
        local player = if ev.mind ~= nil then ev.mind.player else nil
        if answer.at ~= nil and player ~= nil and ev.tag ~= nil then
            join_board.stage_cohort_claim(player.key, ev.tag)
        end
        return answer
    end

    behavior:handle(
        "round.allocate",
        { kind = "transform", route = "lifecycle" },
        preparation.allocate
    )
    behavior:handle("round.spawn", { kind = "transform", route = "lifecycle" }, spawn_player)
    behavior:handle("map.validate", { kind = "transform", route = "lifecycle" }, map_markers.validate_map)

    behavior:handle("round.bootstrap", { kind = "react" }, function()
        vending.set_infinite_stock(false)
        map_markers.on_round_bootstrap()
    end)

    behavior:handle("round.start", { kind = "react" }, function()
        vending.set_infinite_stock(false)
        shift.on_start(shift_rules)
    end)

    behavior:handle("clock.second", { kind = "react" }, function(ev)
        local ai_minds = join_board.on_second(ev, "ai")
        station_ai.on_second(ai_minds)
    end)

    behavior:handle("round.end", { kind = "react" }, function()
        shift.on_end(shift_rules)
        join_board.on_round_end()
        map_markers.on_round_end()
    end)
end

return content
