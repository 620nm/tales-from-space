local ui_controls = require("@helpers/ui_controls")

-- Thrown impacts handled by pack policy (`content/lib/impact.luau`):
-- damaging throws apply brute at 65% aim_chance and message both victim
-- and thrower; zero-force throws deal no damage yet still message both
-- sides (tg `living_defense.dm:278-280`); and `seen_at` suppresses
-- the thrower's hit line when the impact lands out of their sight.
local CORRIDOR = [==[(
    name: "throwing alley",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "############",
                "#..........#",
                "############",
            ],
            structures: [
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (4, 1, "player_spawn", { "jobs": "medic" }),
            ],
            items: [
                (2, 1, "mop"),
                (2, 1, "d6"),
            ],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
    ],
)]==]

local function said(who: number, needle: string): boolean
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end

local function brute(who: number): number
    return ui_controls.number(t.health(who).brute)
end

t.world(CORRIDOR, 0)
local thrower = t.join("assistant")
local victim = t.join("medic")
t.run_ticks(3)

-- ---- damaging throw: brute damage + victim and thrower lines --------
t.click(thrower, 2, 1, assert(t.target_at(thrower, 2, 1, "mop")))
t.run_ticks(2)
assert(t.hands(thrower).held == "mop", "thrower holds the mop")
t.messages(thrower)
t.messages(victim)
t.throw(thrower, 4, 1)
t.run_ticks(12)

assert(math.abs(brute(victim) - 10) < 1e-6, ("mop deals 10 brute, got %g"):format(brute(victim)))
assert(said(victim, "You're hit by the mop!"), "victim hears the thrown hit")
assert(said(thrower, "The mop hits "), "thrower sees and hears the hit")

-- ---- zero-force throw: 0 damage, still messages both sides ----------
t.run_seconds(1) -- clear throw cooldown (0.8 s)
t.click(thrower, 2, 1, assert(t.target_at(thrower, 2, 1, "d6")))
t.run_ticks(2)
assert(t.hands(thrower).held == "d6", "thrower holds the zero-force die")
t.messages(thrower)
t.messages(victim)
t.throw(thrower, 4, 1)
t.run_ticks(12)

assert(
    math.abs(brute(victim) - 10) < 1e-6,
    ("zero-force die adds no brute, got %g"):format(brute(victim))
)
assert(said(victim, "You're hit by the d6!"), "victim still hears a zero-force hit")
assert(said(thrower, "The d6 hits "), "thrower still hears a visible zero-force hit")

-- ---- out-of-sight impact: `seen_at` suppresses thrower's line ----
local LONG_CORRIDOR = [==[(
    name: "long alley",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "############",
                "#..........#",
                "############",
            ],
            structures: [
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (9, 1, "player_spawn", { "jobs": "medic" }),
            ],
            items: [
                (2, 1, "mop"),
            ],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
    ],
)]==]

t.world(LONG_CORRIDOR, 0)
local distant_thrower = t.join("assistant")
local distant_victim = t.join("medic")
t.run_ticks(3)

t.click(distant_thrower, 2, 1, assert(t.target_at(distant_thrower, 2, 1, "mop")))
t.run_ticks(2)
assert(t.hands(distant_thrower).held == "mop", "distant thrower holds the mop")
t.messages(distant_thrower)
t.messages(distant_victim)

-- Launch from (2, 1) toward (9, 1) (exact distance 7 = view radius &
-- mop throw range), then immediately step west to (1, 1) (distance 8 >
-- view radius 7) before the mop arrives at (9, 1).
t.throw(distant_thrower, 9, 1)
t.move(distant_thrower, "west")
t.run_ticks(15)

local tx, ty = t.pos(distant_thrower)
assert(tx == 1 and ty == 1, "thrower stepped out of view radius before impact")
assert(
    math.abs(brute(distant_victim) - 10) < 1e-6,
    ("distant victim still took 10 brute, got %g"):format(brute(distant_victim))
)
assert(said(distant_victim, "You're hit by the mop!"), "distant victim still hears the hit")
assert(
    not said(distant_thrower, "The mop hits "),
    "out-of-sight thrower does not receive the hit line"
)
assert(#t.script_errors() == 0, "thrown impact policy ran without script errors")
