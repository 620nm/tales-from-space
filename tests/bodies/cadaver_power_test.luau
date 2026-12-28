-- What a cadaver chamber does about ELECTRICITY, which is the whole of
-- this station's divergence from tg: `morgue.dm` declares a plain
-- `/obj/structure` with no `use_power` and no controller in the story,
-- so a tg morgue cools, lights and beeps whatever Engineering is doing.
-- Here it is a corded appliance, and a chamber somebody has unplugged
-- is a chamber that has stopped doing all three.
--
-- Four claims, in the order a crewman would meet them: an unwired
-- chamber is dark; a wired one with somebody alive in it beeps; a corpse
-- shows `morgue2` and the beeping stops; and a corpse shut in a live one
-- does not go off, while the same corpse in the open one does. The last
-- section is what a watch must give back: a revived body, the living beside
-- a corpse, and everything when the power goes.
--
-- `cadaver_chamber_test.luau` is the mechanism (the concealment, the push
-- from inside); this file is only the power.
local clock = require("@helpers/clock")
local power = require("@helpers/power")

local function has(rows: { string }, wanted: string): boolean
    for _, row in rows do
        if row == wanted then
            return true
        end
    end
    return false
end

-- Whether a chamber's hold is on this body, read on its brain.
local function preserved(body): boolean
    return has(assert(assert(t.sockets(body)).brain.conditions), "preserved")
end

-- Opens the chamber, walks `body` onto its extended drawer, lies it down and shuts it.
local function shut_in(closer, body, chamber)
    t.click(closer, 2, 1, chamber)
    t.tick()
    t.move(body, "west")
    t.run_ticks(4)
    t.rest(body)
    t.run_ticks(2)
    t.click(closer, 2, 1, chamber)
    t.tick()
    assert(assert(t.structure_at(2, 1)).state == "closed", "it shuts on them")
end

-- ---- 1. NOTHING FEEDING THE CORD ------------------------------------
-- No plant, no controller, no socket. The chamber is identical in every
-- other respect, which is what makes the difference a fact about power.
t.world(
    [==[(
    name: "dark cadaver bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            items: [],
            structures: [(1, 1, "player_spawn", { "jobs": "medic" }), (3, 2, "player_spawn", { "jobs": "assistant" }), (2, 1, "cadaver_chamber")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

local WATCH_TICKS = clock.deadline_ticks(1.0) + 2

local dark_attendant = t.join("medic")
local dark_patient = t.join("assistant")
t.tick()

local dark = assert(t.target_at(dark_attendant, 2, 1, "cadaver_chamber"))
assert(assert(t.structure_at(2, 1)).sprite == "morgue1_s", "an unwired chamber wears its shut face")

-- ...and it goes on showing nothing with somebody shut inside it, even once
-- they stop. The sheet ships no dark state (morgue0..morgue3 are all lit), so
-- the unpowered face is the shut face and no art is invented for it.
t.sounds(dark_attendant)
shut_in(dark_attendant, dark_patient, dark)
t.run_ticks(WATCH_TICKS)
assert(
    not has(t.sounds(dark_attendant), "cadaver_alert"),
    "an unpowered chamber has nothing to beep with"
)
t.set_health(dark_patient, { brute = 400 })
t.run_ticks(WATCH_TICKS)
local dark_shut = assert(t.structure_at(2, 1))
assert(
    dark_shut.state == "closed" and dark_shut.sprite == "morgue1_s",
    "a dead readout reports nothing rather than reporting wrongly"
)
local dark_brain = assert(t.organ_damage(dark_patient, "brain"))
t.run_seconds(600)
assert(
    assert(t.organ_damage(dark_patient, "brain")) > dark_brain,
    "and an unpowered chamber preserves nothing"
)
assert(
    assert(assert(t.body(dark_patient)).properties.core_temperature_k) > 285.0,
    "and an unpowered chamber cools nothing"
)

-- ---- 2. WIRED: THE BODY LAMP AND THE BEEP ---------------------------
-- The plant, the controller and the socket behind the rank, two cells
-- of cord from the chamber (docs/POWER.md, "Outlets and cords").
t.world(
    [==[(
    name: "wired cadaver bench",
    environment: (gravity_m_s2: Exact(9.80665)),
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
                "#######",
                "#.....#",
                "#.....#",
                "#Gao..#",
                "#######",
            ],
            items: [],
            structures: [(1, 1, "player_spawn", { "jobs": "medic" }), (3, 2, "player_spawn", { "jobs": "assistant" }), (4, 2, "player_spawn", { "jobs": "engineer" }), (2, 1, "cadaver_chamber"), (2, 3, "apn")],
            conduits: [
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

local attendant = t.join("medic")
local patient = t.join("assistant")
local second = t.join("engineer")
t.tick()

local chamber = assert(t.target_at(attendant, 2, 1, "cadaver_chamber"))
assert(assert(t.structure_at(2, 1)).sprite == "morgue1_s", "an empty chamber shows no lamp, wired or not")

-- Somebody alive on the slab, and the door shut on them.
t.sounds(attendant)
shut_in(attendant, patient, chamber)
t.run_ticks(WATCH_TICKS)
assert(
    has(t.sounds(attendant), "cadaver_alert"),
    "the chamber says somebody has not stopped (morgue.dm:281-283)"
)

-- The minute survives the door, so a cycled door beeps no faster.
t.sounds(attendant)
t.click(attendant, 2, 1, chamber)
t.run_ticks(2)
assert(assert(t.structure_at(2, 1)).state == "open", "the door opens on them")
t.click(attendant, 2, 1, chamber)
t.run_ticks(WATCH_TICKS)
assert(assert(t.structure_at(2, 1)).state == "closed", "and shuts on them again")
assert(not has(t.sounds(attendant), "cadaver_alert"), "without restarting the minute")
t.run_seconds(60)
assert(has(t.sounds(attendant), "cadaver_alert"), "which still runs out")

-- The one thing that stops it: they do. Four hundred brute is past the
-- plan's dead line (content/bodies/human.luau), and the plan's own
-- threshold handler is what decides that; the next pass reads the corpse.
t.set_health(patient, { brute = 400 })
t.tick()
assert(not assert(t.body(patient)).animate, "the plan stopped them")
t.run_ticks(WATCH_TICKS)
local lit = assert(t.structure_at(2, 1))
assert(
    lit.state == "closed_bodies" and lit.sprite == "morgue2_s",
    "a corpse lights the plain body lamp"
)
t.sounds(attendant)
t.run_seconds(90)
assert(
    not has(t.sounds(attendant), "cadaver_alert"),
    "a corpse is not an emergency, so the beeping stops"
)

-- ---- 3. COOLING AND PRESERVATION ------------------------------------
-- tg keeps an internal gas mixture and cools it toward T0C-60 at 4°/s
-- while the tray is in, equalizing with the room while it is out
-- (morgue.dm:278-298). The pack cools contained bodies toward 213.15 K
-- (-60 C) at 4 K/s (rejecting extracted heat into the room's air) AND
-- holds a `heals = false` organ condition (`lib/closets/chamber_watch.luau`),
-- preserving both temperature and the window to bring its occupant back.
local held = t.organ_damage(patient, "brain")
assert(held ~= nil, "the corpse still has its brain in it")
t.run_seconds(600)
assert(t.organ_damage(patient, "brain") == held, "nothing shut in a live chamber goes off at all")
assert(
    assert(assert(t.body(patient)).properties.core_temperature_k) < 220.0,
    "a powered shut chamber cools its corpse toward -60 C"
)

-- Open it and the same corpse is in the room again, slid out onto the tray's
-- tile. A click on a lit chamber steps the lamp back first.
t.click(attendant, 2, 1, chamber)
t.run_ticks(2)
assert(assert(t.structure_at(2, 1)).state == "open", "the lit chamber opens to a click")
local corpse_name = assert(t.bodies_at(2, 2)[1]).name
t.run_seconds(600)
local out = t.organ_damage(patient, "brain")
assert(assert(out) > held, "a corpse in an open chamber goes off like any other")
assert(
    assert(assert(t.body(patient)).properties.core_temperature_k) > 270.0,
    "and warms back up toward room temperature on the open drawer"
)

-- ...and shutting it stops it again, where it stopped.
t.click(attendant, 2, 1, chamber)
t.run_ticks(WATCH_TICKS)
assert(assert(t.structure_at(2, 1)).state == "closed_bodies", "it shuts on the corpse")
assert(#t.bodies_at(2, 1) == 0 and #t.bodies_at(2, 2) == 0, "a lit chamber hides the corpse")
assert(t.target_at(attendant, 2, 2, "name:" .. corpse_name) == nil, "and leaves nothing to click")
local reshut = t.organ_damage(patient, "brain")
t.run_seconds(600)
assert(
    t.organ_damage(patient, "brain") == reshut,
    "and shutting it holds the corpse exactly where it was"
)
assert(
    assert(assert(t.body(patient)).properties.core_temperature_k) < 220.0,
    "and cools it back down toward -60 C"
)

-- ---- 4. WHAT A WATCH MUST GIVE BACK ---------------------------------
-- A door cycled inside one pass hands the chamber to a new task. Two tasks
-- would share one record and act alike, so what a spec can see is that the
-- lamp and the hold still work.
t.click(attendant, 2, 1, chamber)
t.run_ticks(2)
assert(assert(t.structure_at(2, 1)).state == "open", "the door cycles")
t.click(attendant, 2, 1, chamber)
t.run_ticks(WATCH_TICKS)
assert(assert(t.structure_at(2, 1)).state == "closed_bodies", "the new watch lights the lamp")
assert(preserved(patient), "and holds the corpse")

-- A corpse revived inside: staff restore clears `deceased`, `arrested`,
-- and damage so the watch drops the lamp, releases the hold, and alarms.
t.sounds(attendant)
assert(
    t.staff_action(attendant, "lunatic/tfs:body_restore", { target = t.body_id(patient) }).ok,
    "restore revives the corpse inside the chamber"
)
t.run_seconds(3)
assert(assert(t.body(patient)).animate, "the patient is back, inside the chamber")
local revived = assert(t.structure_at(2, 1))
assert(revived.state == "closed" and revived.sprite == "morgue1_s", "the lamp goes out for them")
assert(not preserved(patient), "the hold lets go of them")
assert(has(t.sounds(attendant), "cadaver_alert"), "and the alarm is back")

-- Somebody alive shut in WITH a corpse: the living keep the exact `closed`
-- their push and air need, and only the corpse is held.
t.click(attendant, 2, 1, chamber)
t.run_ticks(2)
t.rest(patient)
t.run_ticks(2)
for _ = 1, 2 do
    t.move(second, "west")
    t.run_ticks(8)
end
assert(t.pos(second) == 2, "the second body stands on the slab: " .. t.pos(second))
t.set_health(second, { burn = 200 })
t.run_ticks(2)
assert(not assert(t.body(second)).animate, "and dies there")
t.click(attendant, 2, 1, chamber)
t.run_ticks(WATCH_TICKS)
local shared = assert(t.structure_at(2, 1))
assert(shared.state == "closed" and shared.sprite == "morgue1_s", "the living keep it exactly shut")
assert(preserved(second), "the corpse beside them is held")
assert(not preserved(patient), "and they are not")

-- A power cut under a lit, holding chamber drops the lamp and the hold;
-- first remove only the generator to verify real metered draw on the battery.
t.set_health(patient, { burn = 200 })
t.run_ticks(WATCH_TICKS)
assert(assert(t.structure_at(2, 1)).state == "closed_bodies", "two corpses light it")
assert(preserved(patient) and preserved(second), "and both are held")
power.remove({ { 1, 3 } }, {})
power.pass()
local before_j = assert(t.store_at(2, 3)).charge_j
power.pass()
local after_j = assert(t.store_at(2, 3)).charge_j
assert(
    after_j < before_j,
    "the chamber draws power from the area controller's battery: "
        .. tostring(before_j) .. " -> " .. tostring(after_j)
)
t.set_store_charge(2, 3, 0.0)
power.pass()
t.run_seconds(2)
local unlit = assert(t.structure_at(2, 1))
assert(unlit.state == "closed" and unlit.sprite == "morgue1_s", "the cut drops the lamp")
assert(not preserved(patient) and not preserved(second), "and lets go of both")
local cut = assert(t.organ_damage(second, "brain"))
t.run_seconds(600)
assert(assert(t.organ_damage(second, "brain")) > cut, "so they go off again")
assert(
    assert(assert(t.body(second)).properties.core_temperature_k) > 270.0,
    "and warm back up toward room temperature after the cut"
)
assert(#t.script_errors() == 0, "the watch runs cleanly")
