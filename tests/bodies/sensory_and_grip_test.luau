-- Pack-driven sensory (`hearing`, `speech`) and grip (`grasping`) facts
-- wired from `content/bodies/human.luau` capacity thresholds (`deaf`,
-- `mute`, `no_grip`) and hand-drop on incapacitation.
--
-- Note: arm/hand detachment drop (`Sim::detach_part`) is proved in the
-- engine Rust suite (`crates/lunatic-server/src/biology/tests/bodies/life.rs`);
-- `content/operations/` has no amputation operation and the spec harness
-- exposes no raw part-detach seam (see `tests/bodies/looks_test.luau`).
local ARENA = [==[(
    name: "sensory and grip",
    legend: {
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
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn")],
            items: [(2, 1, "wrench")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==]

local function has_word(list: { string }, want: string): boolean
    for _, item in ipairs(list) do
        if item == want then
            return true
        end
    end
    return false
end

local function heard(player: number, needle: string): boolean
    return table.concat(t.messages(player), "\n"):find(needle, 1, true) ~= nil
end

-- ---------------------------------------------------------------
-- 1. Fainting latches `deaf`/`mute`/`no_grip`, suppresses speech and
--    hearing, and recovers cleanly without spamming `you_come_to`.
-- ---------------------------------------------------------------
t.world(ARENA, 0)
local speaker = t.join()
local listener = t.join()
t.tick()
local _ = t.messages(speaker)
local _ = t.messages(listener)

t.say(speaker, "clear voice")
t.run_ticks(2)
local said_before = #t.ledger_rows("said")
assert(said_before == 1, "a conscious crewman is heard")
assert(heard(listener, "clear voice"), "the conscious listener hears the line")

t.set_health(listener, { oxy = 60 })
t.run_ticks(2)
local faint = assert(t.body(listener))
assert(not faint.controllable and faint.animate, "oxy 60 knocks the listener out")
assert(
    not faint.hearing and not faint.speech and not faint.grasping,
    "fainting flips hearing, speech and grasping to false"
)
assert(
    table.concat(faint.thresholds, ",") == "unconscious,deaf,mute,no_grip",
    "unconscious, deaf, mute and no_grip latch together: " .. table.concat(faint.thresholds, ",")
)

local _ = t.messages(listener)
t.say(speaker, "while asleep")
t.run_ticks(2)
assert(not heard(listener, "while asleep"), "a deaf unconscious body misses spoken lines")

local said_mid = #t.ledger_rows("said")
t.say(listener, "cannot speak")
t.run_ticks(2)
assert(#t.ledger_rows("said") == said_mid, "a mute unconscious body cannot speak")

local _ = t.messages(listener)
t.set_health(listener, { oxy = 10 })
t.run_ticks(2)
local awake = assert(t.body(listener))
assert(awake.controllable and awake.animate, "clearing oxy wakes the listener")
assert(
    awake.hearing and awake.speech and awake.grasping,
    "hearing, speech and grasping recover to true"
)
assert(#awake.thresholds == 0, "all capacity thresholds clear on recovery")
assert(
    not heard(listener, "You come to"),
    "clearing sensory/grip thresholds must not emit you_come_to"
)

t.say(speaker, "back awake")
t.run_ticks(2)
assert(heard(listener, "back awake"), "hearing works again after recovery")

local _ = t.messages(speaker)
t.say(listener, "speaking again")
t.run_ticks(2)
assert(heard(speaker, "speaking again"), "speech works again after recovery")

-- Organ-specific sensory loss keeps consciousness intact.
t.set_organ_damage(listener, "ears", 100)
t.run_ticks(2)
local deaf_body = assert(t.body(listener))
assert(deaf_body.controllable, "ruined ears do not knock you out")
assert(not deaf_body.hearing and deaf_body.speech, "ruined ears clear hearing only")
assert(has_word(deaf_body.thresholds, "deaf"), "deaf latches on ruined ears")

local _ = t.messages(listener)
t.say(speaker, "quiet room")
t.run_ticks(2)
assert(not heard(listener, "quiet room"), "ruined ears block speech reception")

t.set_organ_damage(speaker, "tongue", 100)
t.run_ticks(2)
local mute_body = assert(t.body(speaker))
assert(mute_body.controllable, "ruined tongue does not knock you out")
assert(not mute_body.speech and mute_body.hearing, "ruined tongue clears speech only")
assert(has_word(mute_body.thresholds, "mute"), "mute latches on ruined tongue")

local said_after_tongue = #t.ledger_rows("said")
t.say(speaker, "silent plea")
t.run_ticks(2)
assert(#t.ledger_rows("said") == said_after_tongue, "ruined tongue blocks speaking")

-- ---------------------------------------------------------------
-- 2. Grip-drop via fainting and via soft crit drops held items onto
--    the body's floor tile via `sim.entity.transfer`.
-- ---------------------------------------------------------------
t.world(ARENA, 0)
local p = t.join()
t.tick()
local px, py = t.pos(p)

t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "wrench")))
t.tick()
assert(t.hands(p).held == "wrench", "the crewman picks up the wrench")
local _ = t.messages(p)

t.set_health(p, { oxy = 60 })
t.run_ticks(2)
local out = assert(t.body(p))
assert(not out.controllable and not out.grasping, "fainting clears grasping")
assert(t.hands(p).held == nil, "fainting drops the held wrench")
assert(has_word(t.items_at(px, py), "wrench"), "the dropped wrench lands on the floor")

local _ = t.messages(p)
t.set_health(p, { oxy = 10 })
t.run_ticks(2)
local recovered = assert(t.body(p))
assert(recovered.controllable and recovered.grasping, "recovery restores grasping")
assert(not heard(p, "You come to"), "faint recovery does not emit you_come_to")

t.click(p, px, py, assert(t.target_at(p, px, py, "wrench")))
t.tick()
assert(t.hands(p).held == "wrench", "the crewman picks the wrench back up")
local _ = t.messages(p)

t.set_health(p, { brute = 100 })
t.run_ticks(2)
local crit = assert(t.body(p))
assert(crit.controllable and crit.label == "Critical", "brute 100 enters soft crit")
assert(t.hands(p).held == nil, "soft crit drops the held wrench")
assert(has_word(t.items_at(px, py), "wrench"), "the wrench lands on the floor in soft crit")

t.set_health(p, { brute = 0 })
t.run_ticks(2)
assert(heard(p, "You come to"), "clearing crit still emits you_come_to")
