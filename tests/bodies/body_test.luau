local ui_controls = require("@helpers/ui_controls")

-- What a human body IS, read through the seam a client uses
-- (docs/BIOLOGY.md §1–§3). The engine's arithmetic is tested on the
-- fixture pack's meaning-free plan; this is the other half — that the
-- HUMAN plan in `content/bodies/human.luau` says what it means to say.
--
-- Every number asserted here is the plan's, not the engine's: change
-- `human.luau` and this file is what tells you what you changed. What a
-- spec cannot do here it genuinely cannot do yet — nothing in the game
-- takes an organ out until the surgery segment lands, so the scenarios
-- that start with a missing heart live in the Rust suite against the
-- shipped plan.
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
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn"), (3, 1, "player_spawn")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==]

-- ---------------------------------------------------------------
-- The plan a crewman wears, and the shape of it.
-- ---------------------------------------------------------------
t.world(ARENA, 0)
local p = t.join()
t.tick()

local body = assert(t.body(p))
assert(body.plan == "human", "the shift's crew are humans: " .. body.plan)
assert(body.controllable and body.animate, "and steerable and running")
assert(body.posture == "standing", "and on their feet")
assert(math.abs(body.health - 100) < 0.01, "MAX_LIVING_HEALTH, mobs.dm:236: " .. body.health)
assert(
    math.abs(assert(body.fluid) - 14.0) < 1e-9,
    "BLOOD_VOLUME_NORMAL 560 u x 0.025 mol/u, code/__DEFINES/mobs.dm:20: " .. tostring(body.fluid)
)

local parts = assert(t.parts(p))
for _, zone in ipairs({ "head", "chest", "l_arm", "r_arm", "l_leg", "r_leg" }) do
    assert(parts[zone], "a human has a " .. zone)
    assert(parts[zone].present, "and arrives with it attached")
    assert(parts[zone].brute == 0 and parts[zone].burn == 0, "and unhurt")
end
assert(
    math.abs(parts.chest.max - 200) < 0.01,
    "LIMB_MAX_HP_CORE, bodyparts.dm:11: " .. parts.chest.max
)
assert(
    math.abs(parts.l_arm.max - 50) < 0.01,
    "LIMB_MAX_HP_DEFAULT, bodyparts.dm:9: " .. parts.l_arm.max
)

-- The sockets are in the parts that host them, and every one of them
-- arrives seated.
assert(parts.chest.organs.heart, "the heart sits in the chest")
assert(parts.chest.organs.lungs and parts.chest.organs.liver)
assert(parts.head.organs.brain, "and the brain in the head")
assert(parts.head.organs.eyes and parts.head.organs.ears)
assert(t.organ_damage(p, "heart") == 0, "all of them whole")
assert(t.organ_damage(p, "brain") == 0)

-- The tags a capacity reads are on the socket, not on the engine.
assert(
    table.concat(parts.chest.socket_tags.heart, ",") == "heart",
    "the heart socket carries the tag `blood` reads"
)
assert(table.concat(parts.head.socket_tags.brain, ",") == "brain")

-- A limb carries the tags the movement and grip capacities read.
local leg_tags = table.concat(parts.l_leg.tags, ",")
assert(leg_tags:find("leg", 1, true), "a leg is tagged a leg: " .. leg_tags)

-- Every role the engine can consume is bound, and every one of them
-- reads 1 on a body nothing has happened to yet.
for _, id in ipairs({
    "consciousness",
    "moving",
    "manipulation",
    "sight",
    "hearing",
    "speech",
    "breathing",
    "blood",
    "metabolism",
}) do
    local level = t.capacity(p, id)
    assert(level ~= nil, "the human plan declares " .. id)
    assert(math.abs(level - 1.0) < 0.01, id .. " reads 1 on a whole body, not " .. level)
end
assert(
    t.capacity(p, "no_such_capacity") == nil,
    "and nothing else: a capacity the plan lacks is nil, not 1"
)

-- ---------------------------------------------------------------
-- Damage lands on a PART, and what it costs the body is that part's
-- own weight (§3.3).
-- ---------------------------------------------------------------
t.world(ARENA, 0)
local q = t.join()
t.tick()

-- The chest carries its damage at coefficient 1
-- (LIMB_BODY_DAMAGE_COEFFICIENT_TOTAL, bodyparts.dm:25), and a blow
-- that named no zone lands on the plan's `default_zone`.
t.set_health(q, { brute = 20 })
local hurt = assert(t.parts(q))
assert(
    math.abs(ui_controls.number(hurt.chest.brute) - 20) < 0.01,
    "a zone-less blow lands on the default zone: " .. ui_controls.number(hurt.chest.brute)
)
assert(
    math.abs(assert(t.body(q)).health - 80) < 0.01,
    "and twenty on the chest is twenty off the body: " .. assert(t.body(q)).health
)
assert(
    math.abs(ui_controls.number(t.health(q).brute) - 20) < 0.01,
    "the old three-number readout still sums the parts"
)

-- A part's ceiling discards the overflow rather than spilling it
-- (tg `can_inflict`, _bodyparts.dm:780-786). Four hundred brute at a
-- body that can hold six hundred, rolled across the zones, still never
-- puts more into any one part than that part's own file allows.
t.set_health(q, { brute = 400 })
for zone, part in pairs(assert(t.parts(q))) do
    assert(
        ui_controls.number(part.brute) + ui_controls.number(part.burn) <= part.max + 0.01,
        zone
            .. " holds no more than its own ceiling: "
            .. (ui_controls.number(part.brute) + ui_controls.number(part.burn))
            .. " of "
            .. part.max
    )
end
assert(not assert(t.body(q)).animate, "and four hundred brute is a body")

-- ---------------------------------------------------------------
-- Oxygen knocks a crewman out long before it kills them: tg's
-- OXYLOSS_PASSOUT_THRESHOLD is 50 (mobs.dm:14) and it is a knockout,
-- never a death (§2, the `step` on the consciousness formula).
-- ---------------------------------------------------------------
t.world(ARENA, 0)
local r = t.join()
t.tick()

t.set_health(r, { oxy = 40 })
assert(assert(t.body(r)).animate and assert(t.body(r)).controllable, "forty is survivable and you stay awake")

t.set_health(r, { oxy = 60 })
local faint = assert(t.body(r))
assert(faint.animate and not faint.controllable, "past fifty you are out cold yet animate")
assert(faint.label == "Unconscious", "pack names unconscious state")
local faint_lines = table.concat(faint.thresholds, ",")
assert(
    faint_lines == "unconscious,deaf,mute,no_grip",
    "unconscious, sensory and grip capacity lines latch while out cold: " .. faint_lines
)
assert(
    not faint.hearing and not faint.speech and not faint.grasping,
    "hearing, speech and grasping flip false while unconscious"
)
assert(faint.posture == "lying", "and you are on the deck")
assert(
    math.abs(assert(t.capacity(r, "sight"))) < 0.01,
    "an unconscious body sees nothing via its consciousness formula"
)
assert(math.abs(assert(t.capacity(r, "hearing"))) < 0.01, "and hears nothing")
assert(
    math.abs(assert(t.capacity(r, "breathing")) - 1.0) < 0.01,
    "but it still breathes"
)

-- Coming back up is the same rule read the other way.
t.set_health(r, { oxy = 10 })
local awake = assert(t.body(r))
assert(awake.controllable and awake.animate, "and you come round when it clears")
assert(awake.label == "", "label clears")
assert(awake.posture == "standing", "and get up by yourself")
assert(#awake.thresholds == 0, "sensory and grip lines clear on recovery")
assert(
    awake.hearing and awake.speech and awake.grasping,
    "hearing, speech and grasping recover to true"
)

-- ---------------------------------------------------------------
-- WHICH ORGAN A CREWMAN CAN LOSE AND STILL BE ALIVE.
--
-- Ruin the brain and they are dead; ruin the eyes and they are blind
-- and alive. That pair is the whole of what is asserted below, and it
-- is asserted as an outcome a player could cause and then see.
--
-- It does NOT say WHICH declaration delivered the death: the plan
-- makes the brain capacity lethal (content/bodies/human.luau:248) and
-- the brain organ vital (content/items/anatomy/organ_brain.luau:40),
-- and either one alone already crosses `undone` (human.luau:79).
-- ---------------------------------------------------------------
t.world(ARENA, 0)
local s = t.join()
t.tick()

-- ---- blind, and alive ----
--
-- `sight` reads the `eye` tag, and the eyes are the plan's only carrier
-- of it. `organ_eyes` holds 50 and is marked neither vital nor lethal,
-- so ruining it takes the capacity to nothing and crosses no line.
assert(math.abs(assert(t.capacity(s, "sight")) - 1.0) < 0.01, "a crewman arrives seeing")
t.set_organ_damage(s, "eyes", 50)
t.run_ticks(2)
assert(
    math.abs(assert(t.capacity(s, "sight"))) < 0.01,
    "ruined eyes see nothing: " .. tostring(t.capacity(s, "sight"))
)
assert(assert(t.body(s)).animate, "but a blind crewman is a LIVING crewman")
assert(
    #assert(t.body(s)).thresholds == 0,
    "and no line was crossed: " .. table.concat(assert(t.body(s)).thresholds, ",")
)
-- Nor does it turn fatal while you wait: `sight` pools nothing on the
-- way down, so there is no clock running on a blinded body.
t.run_seconds(5)
assert(assert(t.body(s)).animate, "five seconds blind and still alive")

-- ---- and the organ nobody survives losing ----
--
-- BRAIN_DAMAGE_DEATH is 200 (content/items/anatomy/organ_brain.luau,
-- brain_item.dm:18-20). At that pool the organ's curve gives nothing
-- and the organ is failing, and that is the end of the crewman.
assert(math.abs(assert(t.capacity(s, "brain")) - 1.0) < 0.01, "the brain capacity reads whole")
t.set_organ_damage(s, "brain", 200)
t.run_ticks(2)
assert(
    math.abs(assert(t.capacity(s, "brain"))) < 0.01,
    "a brain at BRAIN_DAMAGE_DEATH gives nothing: " .. tostring(t.capacity(s, "brain"))
)
local undone = assert(t.body(s))
assert(not undone.animate, "and a crewman with no brain left is a dead crewman")
local latched = table.concat(undone.thresholds, ",")
assert(latched:find("undone", 1, true), "they died on the viability line: " .. latched)
assert(latched:find("dead", 1, true) == nil, "not on the health one, which they never crossed")
assert(math.abs(undone.health - 100) < 0.01, "unmarked, at " .. undone.health .. " health")

-- ---------------------------------------------------------------
-- An unconscious crewman says nothing, and nobody hears them: no
-- tongue, no lungs and no consciousness are all one gate (§3.4).
-- ---------------------------------------------------------------
t.world(ARENA, 0)
local a = t.join()
local b = t.join()
t.tick()

t.say(a, "still here")
t.run_ticks(2)
assert(#t.ledger_rows("said") == 1, "a conscious crewman is heard")

t.set_health(a, { oxy = 60 })
assert(
    math.abs(assert(t.capacity(a, "speech"))) < 0.01,
    "no consciousness, no speech: " .. tostring(t.capacity(a, "speech"))
)
t.say(a, "help")
t.run_ticks(2)
assert(#t.ledger_rows("said") == 1, "and an unconscious one is not: " .. #t.ledger_rows("said"))
assert(
    table.concat(t.messages(b), "\n"):find("help", 1, true) == nil,
    "nothing reached the crewman standing next to them"
)

-- ---------------------------------------------------------------
-- Sub-threshold consciousness (0.01..0.29, e.g. brain damage 184 -> 0.20)
-- zeroes sight, hearing, speech, moving and manipulation so an unconscious
-- crewman gets no surrounding FOV and hears no adjacent speech.
-- ---------------------------------------------------------------
t.world(ARENA, 0)
local dazed = t.join()
local bystander = t.join()
t.run_ticks(2)
t.move(bystander, "east")
t.run_ticks(10)
t.move(bystander, "east")
t.run_ticks(10)
assert(t.body_target(dazed, bystander) ~= nil, "awake crewman sees the bystander two tiles away")

t.set_organ_damage(dazed, "brain", 176)
t.run_ticks(4)
assert(assert(t.body(dazed)).controllable, "consciousness 0.30 stays awake")
assert(
    assert(t.capacity(dazed, "sight")) > 0.25,
    "awake consciousness 0.30 keeps non-zero sight, got " .. tostring(t.capacity(dazed, "sight"))
)

t.set_organ_damage(dazed, "brain", 184)
t.run_ticks(4)
local dazed_state = assert(t.body(dazed))
assert(dazed_state.animate, "brain damage 184 leaves the body alive")
assert(not dazed_state.controllable, "sub-0.30 consciousness drops controllable")
assert(
    math.abs(assert(t.capacity(dazed, "consciousness")) - 0.20) < 0.01,
    "consciousness reads 0.20, got " .. tostring(t.capacity(dazed, "consciousness"))
)
assert(
    math.abs(assert(t.capacity(dazed, "sight"))) < 0.01,
    "unconscious sight is zeroed below 0.30, got " .. tostring(t.capacity(dazed, "sight"))
)
assert(
    math.abs(assert(t.capacity(dazed, "hearing"))) < 0.01,
    "unconscious hearing is zeroed below 0.30, got " .. tostring(t.capacity(dazed, "hearing"))
)
assert(
    math.abs(assert(t.capacity(dazed, "moving"))) < 0.01,
    "unconscious moving is zeroed below 0.30, got " .. tostring(t.capacity(dazed, "moving"))
)
assert(
    math.abs(assert(t.capacity(dazed, "manipulation"))) < 0.01,
    "unconscious manipulation is zeroed below 0.30, got " .. tostring(t.capacity(dazed, "manipulation"))
)
assert(
    t.seen(dazed, bystander).kind == "unseen",
    "unconscious crewman loses surrounding FOV at consciousness 0.20"
)
t.messages(dazed)
t.say(bystander, "can you hear me")
t.run_ticks(2)
assert(
    table.concat(t.messages(dazed), "\n"):find("can you hear me", 1, true) == nil,
    "unconscious crewman at consciousness 0.20 hears no adjacent speech"
)
