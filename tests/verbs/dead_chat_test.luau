local ui_controls = require("@helpers/ui_controls")

local ARENA = [==[ (
    name: "dead chat room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "########", "#......#", "########" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant", "fallback": true }),
                (2, 1, "player_spawn", { "jobs": "assistant", "fallback": true }),
                (3, 1, "player_spawn", { "jobs": "assistant", "fallback": true }),
                (4, 1, "player_spawn", { "jobs": "assistant", "fallback": true }),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
    ],
)]==]

local PROFILES = {
    string.format("%064x", 101),
    string.format("%064x", 102),
    string.format("%064x", 103),
    string.format("%064x", 104),
}

local LOBBY_FILLER_MINDS = 64

local function received(player: number, text: string): number
    local count = 0
    for _, message in ipairs(t.messages(player)) do
        if message:find(text, 1, true) ~= nil then
            count += 1
        end
    end
    return count
end

local function assert_bodiless(player: number): ()
    local ok, result = pcall(t.body, player)
    assert(
        not ok and tostring(result):find("player " .. player .. " has no body", 1, true) ~= nil,
        "the connected participant has no body"
    )
end

local function clear_messages(players: { number }): ()
    for _, player in ipairs(players) do
        t.messages(player)
    end
end

t.world(ARENA, 0, "space_station")

local players: { number } = {}
for index, profile in ipairs(PROFILES) do
    if index == 2 then
        -- Give the dead listener a Mind after the first 64 connected participants.
        for filler_index = 1, LOBBY_FILLER_MINDS do
            t.connect(string.format("%064x", 1000 + filler_index))
        end
        assert(t.round_status().connected > 64, "more than 64 participants precede the dead listener")
    end

    players[index] = t.connect(profile)
    if index == 3 then
        assert(t.staff_grant(players[index], "control"))
        t.disconnect(players[index])
        players[index] = t.connect(profile)
    end
    assert(
        t.prepare(players[index], {
            name = "Dead Chat Tester " .. index,
            choices = { ranked = { "assistant" }, fallback = false },
        })
    )
end

local dead_speaker = players[1]
local dead_listener = players[2]
local living_speaker = players[3]
local living_listener = players[4]

-- A connected Mind without an attachment is not a dead-chat participant.
assert_bodiless(dead_speaker)
local routes_before = #t.ledger_rows("LineRouted")
t.say(dead_speaker, "bodiless lobby line")
t.run_ticks(1)
assert(#t.ledger_rows("LineRouted") == routes_before, "a bodiless line is not routed as dead")

for _, player in ipairs(players) do
    assert(t.ready(player))
end
t.preparation_steps(120 * t.tick_hz())
assert(t.round_status().phase == "playing", "the room admits its players")

for _, player in ipairs({ dead_speaker, dead_listener }) do
    t.set_health(player, { oxy = 500 })
end
t.run_ticks(2)
assert(not assert(t.body(dead_speaker)).animate, "the speaker is an inert corpse")
assert(not assert(t.body(dead_listener)).animate, "the listener is an inert corpse")

clear_messages(players)
local dead_line = "the dead answer"
t.say(dead_speaker, dead_line)
t.run_ticks(2)
assert(
    received(dead_listener, dead_line) == 1,
    "a dead listener after 64 lobby Minds gets one dead-channel document"
)
assert(received(dead_speaker, dead_line) == 1, "the dead speaker hears the dead channel")
assert(received(living_listener, dead_line) == 0, "a living participant never hears dead chat")
local routes = t.ledger_rows("LineRouted")
local dead_route = routes[#routes]
assert(dead_route and dead_route.channel == "Dead", "the line records the declared Dead channel")
assert(dead_route.told == 2 and not dead_route.spoke, "only the two dead participants are told")
assert(
    dead_route.typed == dead_line and dead_route.text == dead_line,
    "the routed row records the dead speaker's input"
)

clear_messages(players)
local living_line = "the room can hear"
t.say(living_speaker, living_line)
t.run_ticks(2)
assert(received(living_listener, living_line) == 1, "a living line still reaches the room")
assert(received(dead_listener, living_line) == 1, "dead listeners still overhear living speech")
assert(#t.ledger_rows("LineRouted") == 1, "living speech keeps the native route")

assert(t.ui(living_speaker, "observe") ~= nil, "the staff participant has an observer action")
ui_controls.press(living_speaker, "/action/0")
t.run_ticks(4)
assert(assert(t.body(living_speaker)).plan == "observer", "the observer is a full Body")
clear_messages(players)
local dead_line_for_observer = "dead line excludes living-prior observer"
t.say(dead_speaker, dead_line_for_observer)
t.run_ticks(2)
local observer_dead_copies = received(living_speaker, dead_line_for_observer)
assert(received(dead_listener, dead_line_for_observer) == 1, "dead chat still reaches a dead listener")
clear_messages(players)
local observer_line = "living-prior observer speaks"
t.say(living_speaker, observer_line)
t.run_ticks(2)
local observer_routes = t.ledger_rows("LineRouted")
local observer_dead_routes = 0
for _, route in ipairs(observer_routes) do
    if route.typed == observer_line and route.channel == "Dead" then
        observer_dead_routes += 1
    end
end
assert(
    observer_dead_copies == 0 and observer_dead_routes == 0,
    string.format(
        "living-prior observer received %d dead copies and wrote %d Dead routes for its own line",
        observer_dead_copies,
        observer_dead_routes
    )
)
ui_controls.press(living_speaker, "/action/0")
t.run_ticks(4)
assert(assert(t.body(living_speaker)).plan == "human", "staff return to their living body")

-- Removing the body leaves a connected Mind, but does not turn it into a
-- reconnect viewpoint or a dead-chat speaker.
assert(
    t.staff_action(living_listener, "lunatic/tfs:body_gib", { target = t.body_id(living_listener) }).ok,
    "the test removes one body"
)
t.run_ticks(2)
assert_bodiless(living_listener)
local bodiless_line = "no body is not dead"
local routes_before_bodiless = #t.ledger_rows("LineRouted")
clear_messages({ dead_listener, living_speaker, living_listener })
t.say(living_listener, bodiless_line)
t.run_ticks(2)
assert(
    #t.ledger_rows("LineRouted") == routes_before_bodiless,
    "an attached session with no body is not classified as dead"
)
assert(received(dead_listener, bodiless_line) == 0, "a bodiless participant tells no dead listener")

t.disconnect(dead_speaker)
t.run_ticks(4)
local reconnected = t.connect(PROFILES[1])
t.run_ticks(6)
clear_messages({ reconnected, dead_listener, living_speaker })
local reconnected_line = "back on the dead channel"
t.say(reconnected, reconnected_line)
t.run_ticks(2)
assert(received(dead_listener, reconnected_line) == 1, "the reattached corpse reaches dead chat")
assert(received(living_speaker, reconnected_line) == 0, "the reattached corpse does not tell the living")
routes = t.ledger_rows("LineRouted")
local reconnected_route = routes[#routes]
assert(reconnected_route and reconnected_route.channel == "Dead", "the reconnect uses the declared channel")
assert(
    reconnected_route.typed == reconnected_line and reconnected_route.text == reconnected_line,
    "the reconnect writes its own routed line"
)
assert(reconnected_route.told == 2 and not reconnected_route.spoke, "only dead listeners receive the reconnect line")

-- An observer whose living prior is then destroyed is dead: the gone prior
-- reads as no life to go back to, so its line takes the dead channel.
local kept_prior = t.body_id(living_speaker)
ui_controls.press(living_speaker, "/action/0")
t.run_ticks(4)
assert(assert(t.body(living_speaker)).plan == "observer", "staff observe again")
assert(t.destroy(kept_prior) == nil, "the prior body is removed")
t.run_ticks(2)
clear_messages({ reconnected, dead_listener, living_speaker })
local gone_prior_line = "nothing to go back to"
t.say(living_speaker, gone_prior_line)
t.run_ticks(2)
assert(received(dead_listener, gone_prior_line) == 1, "a gone-prior observer speaks on the dead channel")
routes = t.ledger_rows("LineRouted")
assert(routes[#routes].channel == "Dead", "the gone prior routes Dead")

t.world(ARENA, 0, "free_build")
local builder = t.join()
local witness = t.join()
t.set_health(builder, { oxy = 500 })
t.run_ticks(2)
assert(not assert(t.body(builder)).animate)
clear_messages({ builder, witness })
local build_line = "still on the dead channel"
t.say(builder, build_line)
t.run_ticks(2)
assert(received(witness, build_line) == 0, "the living builder cannot hear dead chat")
assert(received(builder, build_line) == 1, "the dead builder hears the line once")
local build_routes = t.ledger_rows("LineRouted")
local build_route = build_routes[#build_routes]
assert(
    build_route and build_route.typed == build_line and build_route.channel == "Dead"
        and build_route.told == 1 and not build_route.spoke,
    "Free Build binds the same dead-channel rule"
)
