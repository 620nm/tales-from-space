-- The fixed station core and ordinary crew use carried Common radios.
local MAP = [==[(
    name: "station AI Common radio",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "##############",
                "#............#",
                "#............#",
                "##############",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "ai" }),
                (1, 1, "access_point", { "device_link_1": "network_card" }),
                (7, 1, "player_spawn", { "jobs": "assistant" }),
                (12, 1, "player_spawn", { "jobs": "captain" }),
            ],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
    ],
)]==]

t.world(MAP, 0, "space_station")
local ai = t.join("ai")
local assistant = t.join("assistant")
local captain = t.join("captain")
t.run_seconds(1.0)

local ai_body = t.body(ai)
assert(ai_body ~= nil and ai_body.plan == "station_ai", "the ordinary AI role seats the fixed core")
assert(t.worn(ai).back == "radio_pack", "the fixed core starts with its carried Common radio")
assert(t.worn(assistant).back == "backpack", "the assistant keeps the ordinary role kit")
assert(t.stored(assistant, "back")[2] == "headset", "the assistant carries the standard Common headset")
assert(t.worn(captain).back == "backpack", "the captain keeps the ordinary role kit")
assert(t.stored(captain, "back")[2] == "headset", "the captain carries the standard Common headset")

-- The assistant is six tiles from the AI; the captain is eleven away.
local ai_x, ai_y = t.pos(ai)
local assistant_x, assistant_y = t.pos(assistant)
local captain_x, captain_y = t.pos(captain)
assert(ai_x == 1 and ai_y == 1, "the AI joins at the primary fixed core")
assert(assistant_x == 7 and assistant_y == 1, "the assistant joins at the near radio spawn")
assert(captain_x == 12 and captain_y == 1, "the captain joins outside the AI radio range")

local _ = t.messages(ai)
local _ = t.messages(assistant)
local _ = t.messages(captain)
t.say(ai, ";station AI to Common crew")
t.run_ticks(2)
local ai_to_assistant = t.messages(assistant)
local ai_to_captain = t.messages(captain)
local _ = t.messages(ai)
assert(
    ai_to_assistant[1] == "station AI to Common crew",
    "the fixed AI core transmits on Common to ordinary nearby crew"
)
assert(#ai_to_captain == 0, "the AI radio does not reach a crew member eleven tiles away")

-- The same Common headset path carries a crew reply back to the fixed core.
local _ = t.messages(ai)
local _ = t.messages(assistant)
local _ = t.messages(captain)
t.say(assistant, ";Common crew to station AI")
t.run_ticks(2)
local assistant_to_ai = t.messages(ai)
local _ = t.messages(assistant)
local _ = t.messages(captain)
assert(
    assistant_to_ai[1] == "Common crew to station AI",
    "the fixed AI core hears an ordinary crew Common transmission"
)

-- The captain is a real radio speaker, but stands outside the AI's local circle.
local _ = t.messages(ai)
local _ = t.messages(assistant)
local _ = t.messages(captain)
t.say(captain, ";outside Common range")
t.run_ticks(2)
local outside_at_ai = t.messages(ai)
local captain_nearby = t.messages(assistant)
local _ = t.messages(captain)
assert(#outside_at_ai == 0, "the AI does not hear a Common transmission eleven tiles away")
assert(captain_nearby[1] == "outside Common range", "the distant captain still transmits to nearby crew")
