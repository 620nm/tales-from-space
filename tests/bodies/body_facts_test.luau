local ui_controls = require("@helpers/ui_controls")

-- The two facts, and who decides them (docs/BIOLOGY.md §3.4).
--
-- The engine holds `controllable` (false is a freeze) and `animate` and
-- reaches neither: it latches which side of each line
-- `content/bodies/human.luau` declared the body is on, and that file's
-- own handler answers. Everything below is read through the seam a
-- client uses, so what it pins is what a player would see — and every
-- word in it is Tales from Space's, because there is no other kind left.
-- How a body held down by `crit` moves is tests/bodies/pace_test.luau.
local WARD = [==[(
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
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn")],
            items: [(3, 1, "toolbox")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==]

-- ---------------------------------------------------------------
-- The `crit` line: the plan holds the body down and leaves it running.
-- Nothing about that is an engine verdict — the line is declared in
-- `human.luau` (`incapacitated_while`) and its handler only names it.
-- The pack's `controllable` stays true, because false would freeze the
-- body and a crit body crawls.
-- ---------------------------------------------------------------
t.world(WARD, 0)
local p = t.join()
t.tick()
local _ = t.messages(p)

-- HEALTH_THRESHOLD_CRIT is 0 of a 100-point bar, so a hundred of brute
-- puts a crewman exactly on the line and no further.
t.set_health(p, { brute = 100 })
local crit = assert(t.body(p))
assert(crit.controllable, "past `crit` the pack has not frozen it: it crawls")
assert(crit.animate, "and the body itself is still running")
assert(crit.label == "Critical", "and the pack, not the engine, named it")
assert(crit.posture == "lying", "a body nobody is steering is on the deck")

local said = table.concat(t.messages(p), "\n")
assert(said:find("You black out", 1, true), "and the plan's own sentence reached them: " .. said)

-- An unsteerable body cannot pick anything up: the steerability `crit`
-- takes away is what every interaction gate asks.
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "toolbox")))
t.tick()
assert(t.hands(p).held == nil, "and it cannot reach for anything")

-- ...and back over the line, the plan lets go with nothing written.
t.set_health(p, { brute = 0 })
local up = assert(t.body(p))
assert(up.controllable and up.animate, "healed back over it, they are theirs again")
assert(up.label == "", "with nothing left to call them")
assert(#up.thresholds == 0, "and no line latched")
said = table.concat(t.messages(p), "\n")
assert(said:find("You come to", 1, true), "and they are told: " .. said)

-- ---------------------------------------------------------------
-- The `dead` line: the pack stops the body outright.
-- ---------------------------------------------------------------
t.world(WARD, 0)
local q = t.join()
t.tick()
local _ = t.messages(q)

-- HEALTH_THRESHOLD_DEAD is -1 of the same bar.
t.set_health(q, { brute = 400 })
local gone = assert(t.body(q))
assert(not gone.animate, "past `dead` the body's own processes stop")
assert(not gone.controllable, "and its session is not steering it")
assert(gone.label == "Dead", "in the pack's words")
assert(gone.posture == "lying", "and it is on the deck")
said = table.concat(t.messages(q), "\n")
assert(said:find("You have died", 1, true), "and it says so: " .. said)

-- Both lines are latched, and the engine reports the SET — which is what
-- lets one handler settle the facts from all of it rather than from the
-- edge that happened to wake it.
local latched: { [string]: boolean } = {}
for _, id in ipairs(gone.thresholds) do
    latched[id] = true
end
assert(latched.crit and latched.dead, "four hundred brute crosses both lines")
-- ...and a third, one step removed: crossing `dead` stops the heart
-- (content/bodies/human.luau), the heart is `vital`, and a failing vital
-- organ is exactly what the engine's `viability` port reads. That is the
-- LATCH -- healing these four hundred brute away clears `crit` and
-- `dead` and leaves `undone` standing, which is why a tended corpse
-- stays a corpse (tests/heart_life_test.luau).
assert(latched.undone, "and the stopped heart crosses the viability line too")

-- ---------------------------------------------------------------
-- A faint crosses the pack's `unconscious` capacity line without
-- crossing `crit` or `dead`. Out cold at oxy 60 — past tg's
-- OXYLOSS_PASSOUT_THRESHOLD of 50 (mobs.dm:14) — the crewman loses
-- control, keeps breathing, and comes back up when oxy clears.
-- ---------------------------------------------------------------
t.world(WARD, 0)
local r = t.join()
t.tick()

t.set_health(r, { oxy = 60 })
local out = assert(t.body(r))
assert(not out.controllable and out.animate, "past fifty they are out cold yet still animate")
local faint_lines = table.concat(out.thresholds, ",")
assert(
    faint_lines == "unconscious,deaf,mute,no_grip",
    "unconscious, sensory and grip capacity lines latch: " .. faint_lines
)
assert(
    not out.hearing and not out.speech and not out.grasping,
    "sensory and grip facts flip false while unconscious"
)
assert(out.label == "Unconscious", "the pack names the knockout")

-- Breathing is the `breathing` role, and a plain knockout does not touch
-- it: give them a minute of the room's own air and the oxy comes down.
local before = ui_controls.number(t.health(r).oxy)
t.run_seconds(60)
local after = ui_controls.number(t.health(r).oxy)
assert(after < before, "a faint in good air recovers its breaths: " .. before .. " -> " .. after)
local recovered = assert(t.body(r))
assert(recovered.animate, "and never suffocates to death")
assert(recovered.controllable, "and comes round on its own")
assert(recovered.label == "", "label clears on recovery")
assert(recovered.posture == "standing", "and gets up")
assert(#recovered.thresholds == 0, "sensory and grip lines clear")
assert(
    recovered.hearing and recovered.speech and recovered.grasping,
    "sensory and grip facts recover"
)
