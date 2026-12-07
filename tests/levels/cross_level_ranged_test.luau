local ui_controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "cross-level range",
    levels_below_ground: 1,
    environment: (kind: Exact(space), gravity_m_s2: Exact(0.0)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (substrate: Open, components: [(component: "glass_floor")])),
        'o': (composition: (substrate: Open)),
    },
    levels: [
        (
            rows: ["########", "#......#", "#......#", "#......#", "########"],
            structures: [(4, 2, "player_spawn", { "jobs": "assistant" })],
        ),
        (
            rows: ["########", "#......#", "#..go..#", "#......#", "########"],
            structures: [(2, 2, "player_spawn", { "jobs": "security" })],
            items: [(2, 2, "smg")],
        ),
    ],
)]==],
    0,
    "space_station"
)
t.set_round_flag("lunatic/tfs:breathing", false)
local shooter = t.join("security")
local victim = t.join("assistant")
t.run_ticks(4)
t.click(shooter, 2, 2, assert(t.target_at(shooter, 2, 2, "smg")))
t.run_ticks(2)
assert(t.hands(shooter).held == "smg", "the shooter has the loaded weapon")

local function fires(): number
    local shots = 0
    for _, row in ipairs(t.ledger_rows("item_consumed")) do
        if row.proto == "smg" then
            shots += 1
        end
    end
    return shots
end

local function shoot()
    t.click(shooter, 4, 2, t.body_target(shooter, victim))
    t.run_ticks(6)
end

local before = ui_controls.number(t.health(victim).brute)
shoot()
assert(fires() == 0, "the glass floor shows the body below but stops the line of fire")
assert(ui_controls.number(t.health(victim).brute) == before, "glass prevents the hit")

assert(t.set_composition(3, 2, "open", 0), "open the floor face crossed by the line")
t.run_ticks(4)
shoot()
assert(fires() == 1, "the same click through the opening spends one round")
assert(ui_controls.number(t.health(victim).brute) == before + 30, "the shot hits the body one level below")
