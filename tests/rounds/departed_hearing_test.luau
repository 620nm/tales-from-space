-- A corpse's departed lens hears native plane speech; the pack's Dead
-- channel is for typed lines from dead speakers and cannot satisfy this.

local MAP = [==[ (
    name: "departed hearing rooms",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "###################################",
                "#...............#.................#",
                "#Gao..............................#",
                "###################################",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (24, 1, "player_spawn", { "jobs": "medic" }),
                (31, 1, "player_spawn", { "jobs": "captain" }),
                (32, 1, "player_spawn", { "jobs": "engineer" }),
                (2, 2, "apc"),
            ],
            items: [
                (1, 1, "encryption_key.medical"),
                (24, 1, "encryption_key.medical"),
            ],
            machines: [
                (2, 1, "transceiver", { "encryption_1": "encryption_key.medical" }),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "...................................",
        "...................................",
        "...................................",
        "...................................",
    ],
)]==]

local function count_containing(player: number, text: string): number
    local count = 0
    for _, message in ipairs(t.messages(player)) do
        if message:find(text, 1, true) ~= nil then
            count += 1
        end
    end
    return count
end

local function pocket_key(player: number, x: number, y: number): ()
    local key = assert(t.target_at(player, x, y, "encryption_key.medical"))
    t.click(player, x, y, key)
    t.run_ticks(2)
    assert(t.hands(player).held == "encryption_key.medical", "the Lifeline key is held")
end

local function discard_headset(player: number): ()
    local headset_row: number? = nil
    for index, item in ipairs(t.stored(player, "back")) do
        if item == "headset" then
            headset_row = index
            break
        end
    end
    t.take_from(player, "back", assert(headset_row, "the headset is in the backpack"))
    t.run_ticks(2)
    assert(t.hands(player).held == "headset", "the headset is removed from the backpack")
    t.drop(player)
    t.run_ticks(2)
    assert(t.hands(player).held == nil, "the participant carries no radio")
end

t.world(MAP, 0, "space_station")
local speaker = t.join("assistant")
local radio_listener = t.join("medic")
local corpse_listener = t.join("captain")
local living_listener = t.join("engineer")
t.run_seconds(1.0)

-- The corpse and living comparison carry no radio; the speaker and living
-- positive control do.
pocket_key(speaker, 1, 1)
pocket_key(radio_listener, 24, 1)
discard_headset(corpse_listener)
discard_headset(living_listener)

t.set_health(corpse_listener, { oxy = 500 })
t.run_ticks(2)
assert(not assert(t.body(corpse_listener)).animate, "the listener is an inert corpse")
assert(assert(t.body(speaker)).animate, "both test lines come from a living speaker")

-- Clear the death and equip messages. The semicolon selects the Lifeline
-- radio route; this is not a line on the pack-authored Dead channel.
for _, player in ipairs({ speaker, radio_listener, corpse_listener, living_listener }) do
    t.messages(player)
end
local radio_text = "medical reports the far-room pressure is stable"
t.say(speaker, ";" .. radio_text)
t.run_ticks(2)
-- Forced red: without `lens = "departed"` on the human stop write, the
-- corpse has no plane hearing and this radio and the remote speech below fail.
assert(#t.messages(corpse_listener) == 1, "the corpse hears the native radio line without a radio")
assert(count_containing(radio_listener, radio_text) == 1, "the carried key receives the Lifeline line")
assert(#t.messages(living_listener) == 0, "living crew without a radio do not hear the Lifeline line")

-- This plain living line is outside local speech range. Dead chat leaves it
-- unchanged; only the corpse's departed plane-hearing lens reaches it.
local far_text = "maintenance called from the far room"
t.say(speaker, far_text)
t.run_ticks(2)
assert(count_containing(corpse_listener, far_text) == 1, "the corpse hears native speech from the far room")
assert(#t.messages(radio_listener) == 0, "a radio does not turn plain speech into a radio line")
assert(#t.messages(living_listener) == 0, "living crew without a radio do not hear far-room speech")

assert(#t.script_errors() == 0, "hearing handlers run cleanly")
