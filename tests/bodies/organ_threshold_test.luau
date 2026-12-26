-- The organ threshold edges, read from the crew side (docs/BIOLOGY.md §5).
-- Living crew receive sensory messages once per crossing; dead corpses
-- decaying in place stay silent.
local ARENA = [==[(
    name: "ward",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "player_spawn", { "jobs": "medic" }),
                (3, 1, "player_spawn", { "jobs": "engineer" }),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==]

t.world(ARENA, 0)
local living = t.join("assistant")
local corpse = t.join("medic")
t.tick()

assert(t.organ_damage(living, "brain") == 0, "a living crewman arrives with a whole brain")
assert(t.organ_damage(living, "eyes") == 0, "and whole eyes")

-- Living crossings fire sensory messages once each.
t.set_organ_damage(living, "brain", 46)
t.run_seconds(3)
local first_living = table.concat(t.messages(living), "\n")
assert(first_living:find("Your head swims.", 1, true), "living brain low edge fired: " .. first_living)
assert(not first_living:find("You cannot hold a thought.", 1, true), "and only low edge fired")

t.set_organ_damage(living, "brain", 121)
t.set_organ_damage(living, "eyes", 31)
t.run_seconds(3)
local second_living = table.concat(t.messages(living), "\n")
assert(second_living:find("You cannot hold a thought.", 1, true), "living brain high edge fired: " .. second_living)
assert(second_living:find("Your vision blurs and swims.", 1, true), "living eyes high edge fired: " .. second_living)

t.set_organ_damage(living, "eyes", 50)
t.run_seconds(3)
local third_living = table.concat(t.messages(living), "\n")
assert(third_living:find("Everything goes dark.", 1, true), "living eyes fail edge fired: " .. third_living)

local all_living = first_living .. "\n" .. second_living .. "\n" .. third_living
local _, low_count = all_living:gsub("Your head swims%.", "")
assert(low_count == 1, "one low edge, not one a pass: " .. low_count)

-- Dead bodies decay past every threshold without emitting living sensory text.
t.set_health(corpse, { brute = 400 })
t.tick()
t.messages(corpse)
assert(not assert(t.body(corpse)).animate, "four hundred brute is a body")
t.run_seconds(420)
local dead_mid = table.concat(t.messages(corpse), "\n")
assert((t.organ_damage(corpse, "brain") or 0) > 45, "corpse brain decayed past low edge")
assert(dead_mid:find("Your head swims.", 1, true) == nil, "dead brain stays silent at low edge: " .. dead_mid)
t.run_seconds(700)
local dead_late = table.concat(t.messages(corpse), "\n")
assert((t.organ_damage(corpse, "brain") or 0) > 120, "corpse brain decayed past high edge")
assert((t.organ_damage(corpse, "eyes") or 0) >= 50, "corpse eyes decayed to failure")
assert(dead_late:find("You cannot hold a thought.", 1, true) == nil, "dead brain stays silent at high edge")
assert(dead_late:find("Your vision blurs and swims.", 1, true) == nil, "dead eyes stay silent at high edge")
assert(dead_late:find("Everything goes dark.", 1, true) == nil, "dead eyes stay silent at failure")
print("organ threshold: living edges fire once; dead decay stays silent")
