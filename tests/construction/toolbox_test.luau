local ui_controls = require("@helpers/ui_controls")

-- The toolbox as a weapon: ten robust hits put a crewman in crit, ten
-- more kill him, every swing is a Script-attributed ledger row naming
-- the file that decided the damage and the player who swung, and both
-- parties hear the thud. (Port of the Rust m4 melee test.)
t.world(
    [==[(
    name: "arena",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn", { "jobs": "engineer" }), (2, 1, "player_spawn", { "jobs": "assistant" })],
            items: [(1, 1, "toolbox")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local attacker = t.join("engineer")
local victim = t.join("assistant")
t.tick()

-- The pack's join rows are how a spec learns a body's wire id: `fields.body`
-- of `lunatic/tfs:joined_job` IS the admitted body, in join order.
local joins = t.ledger_rows("lunatic/tfs:joined_job")
assert(#joins == 2, "two crewmen signed on")
local attacker_id = (joins[1].fields :: { [string]: unknown }).body
local victim_id = (joins[2].fields :: { [string]: unknown }).body
assert(
    type(attacker_id) == "number" and type(victim_id) == "number",
    "the join rows name their bodies"
)
assert(attacker_id ~= victim_id)

t.click(attacker, 1, 1, assert(t.target_at(attacker, 1, 1, "toolbox"))) -- the toolbox underfoot
t.tick()
assert(t.hands(attacker).held == "toolbox", "picked it up")
local unhurt = t.vitals(victim)
assert(unhurt and unhurt.brute == 0, "the victim's vitals show no harm yet")

-- The fourth argument is the pixel-perfect claim a real client sends
-- when the cursor is over a sprite: an attack is a click that NAMED
-- the crewman, never a click that merely shares his tile.
for _ = 1, 10 do
    t.click(attacker, 2, 1, t.body_target(attacker, victim))
    t.tick()
end
local h = t.health(victim)
assert(
    math.abs(ui_controls.number(h.brute) - 100) < 0.01,
    "10 hits x 10 brute: " .. tostring(h.brute)
)
-- What a hundred brute COSTS depends on where it landed. A blow that
-- named no zone rolls (docs/BIOLOGY.md §3.2), and each part weighs its
-- own damage into the body's health -- the chest at 1, a limb at 0.75
-- (LIMB_BODY_DAMAGE_COEFFICIENT, bodyparts.dm:23-26). So the pools say
-- a hundred and the health says somewhere between 0 and 25.
assert(
    h.health <= 25.0 and h.health >= 0.0,
    "a hundred brute weighted by where it landed: " .. h.health
)
local pushed = t.vitals(victim)
assert(pushed and pushed.brute > 0, "damage pushes vitals immediately")

-- Every swing lands on SOME part, and the record says which.
local zoned = 0
for _, row in ipairs(t.ledger_rows("Damaged")) do
    if row.zone then
        zoned = zoned + 1
    end
end
assert(zoned == 10, "every blow named the part it landed on: " .. zoned)

-- Keep swinging. The crewman is held down when the weighted damage
-- crosses the plan's `crit` line and stops entirely at `dead`, however
-- the rolls fell.
local function past(line: string): boolean
    for _, id in ipairs(assert(t.body(victim)).thresholds) do
        if id == line then
            return true
        end
    end
    return false
end
local swings = 0
while not past("crit") and swings < 40 do
    t.click(attacker, 2, 1, t.body_target(attacker, victim))
    t.tick()
    swings = swings + 1
end
assert(past("crit"), "the weighted damage crossed `crit`")
assert(t.health(victim).label == "Critical", "and the pack called it so")
while t.health(victim).animate and swings < 120 do
    t.click(attacker, 2, 1, t.body_target(attacker, victim))
    t.tick()
    swings = swings + 1
end
assert(not t.health(victim).animate, "and then `dead`")
assert(assert(t.body(victim)).posture == "lying", "and the body lies down")

-- Every swing is on the record, attributed to the FILE that decided
-- the damage and the player whose click triggered it.
local function pool_amount(row: SpecLedgerRow, id: string): number
    for _, entry in ipairs(ui_controls.array(row.pools or {})) do
        local pool = ui_controls.array(entry)
        if pool[1] == id then
            return ui_controls.number(pool[2])
        end
    end
    return 0
end
local hits = 0
for _, row in ipairs(t.ledger_rows("Damaged")) do
    if
        math.abs(pool_amount(row, "brute") - 10) < 0.01
        and row.target == victim_id
        and row.actor.kind == "script"
        and row.actor.file == "items/gear/toolbox.luau"
        and row.actor.triggered_by == attacker_id
    then
        hits += 1
    end
end
assert(hits == 10 + swings, "every hit is a Script-attributed ledger row, got " .. hits)
-- One crossing of the line this pack calls `dead`, and it is on the
-- record naming the line and the pool: the engine names neither, so the
-- spec reads the ids `content/bodies/human.luau` declared.
local ended = 0
for _, row in ipairs(t.ledger_rows("PoolThresholdCrossed")) do
    if row.threshold == "dead" and row.direction == "crossed" then
        ended += 1
    end
end
assert(ended == 1, "the death is on the record")

-- Both parties heard the thud and read the message.
local swung = table.concat(t.messages(attacker), "\n")
assert(swung:find("You rob", 1, true), "the attacker read the swing: " .. swung)
assert(table.concat(t.sounds(attacker), "\n"):find("smash", 1, true), "the thud")
local hurt = table.concat(t.messages(victim), "\n")
assert(hurt:find("robs you", 1, true), "the victim read the hit: " .. hurt)
