-- The operating table, and the drag that puts somebody on it.
--
-- tg's optable is `can_buckle` with `buckle_lying = 90`
-- (code/game/objects/structures/tables_racks.dm:898-908): drag a mob
-- onto it and the mob ends up horizontal on its tile. Here
-- `content/lib/body_drag.luau` owns that drag over the engine's
-- `interaction.drag` seam, and the whole point of it is the sentence
-- at the end of the first scenario -- a surgeon who lays a patient out
-- on the table can then operate on them, because the not_lying refusal
-- (tests/surgery_refusal_test.luau) has nothing left to refuse.
--
-- Laying somebody out takes two seconds (tg's own number for putting a
-- mob somewhere in `code/modules/recycling/disposal/bin.dm:225`), so
-- every drag below is stepped through its whole delay -- and the one in
-- the middle is walked out of, which is what the delay is for.
--
-- This table declares no facing, so it leaves the patient's own heading
-- unchanged.

local clock = require("@helpers/clock")

local ARENA = [==[(
    name: "theater",
    legend: { ' ': (composition: (substrate: Named("space"))), '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [ "######", "#....#", "#....#", "######" ],
            structures: [(1, 1, "player_spawn", { "jobs": "medic" }), (2, 1, "player_spawn", { "jobs": "assistant" }), (2, 2, "optable")],
            items: [ (1, 1, "scalpel") ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==]

t.world(ARENA, 0)
local surgeon = t.join("medic")
local patient = t.join("assistant")
t.run_ticks(3)

-- The whole two-second lay delay and two ticks over.
local LAY_TICKS = clock.deadline_ticks(2.0) + 2

local table_id = t.target_at(surgeon, 2, 2, "optable")
assert(table_id ~= nil, "the map stood one there")
assert(assert(t.structure_at(2, 2)).id == "optable", "and it is the operating table")

local function said(who: number, needle: string): boolean
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end

-- ---- out of reach: the far corner is visible and untouchable --------
-- tg checks `IsReachableBy` on BOTH ends of a drag (drag_drop.dm:41),
-- so a surgeon standing away from the patient cannot lay them out from
-- across the room even though they can see both.
t.move(surgeon, "east")
t.run_ticks(8)
t.move(surgeon, "east")
t.run_ticks(8)
t.move(surgeon, "east")
t.run_ticks(8)
local sx = t.pos(surgeon)
assert(sx >= 3, "the surgeon walked away from the patient: " .. sx)
t.drag(surgeon, 2, 1, t.body_target(surgeon, patient), 2, 2, table_id)
t.run_ticks(LAY_TICKS)
local px, py = t.pos(patient)
assert(px == 2 and py == 1, "out of reach: nobody was moved")
assert(assert(t.body(patient)).posture == "standing", "and nobody was laid out")

-- ---- in reach: the drag lands ---------------------------------------
t.move(surgeon, "west")
t.run_ticks(8)
t.move(surgeon, "west")
t.run_ticks(8)
t.move(surgeon, "west")
t.run_ticks(8)
assert(t.pos(surgeon) == 1, "back beside the patient")

-- ---- the wait, and walking out of it --------------------------------
-- A patient who does not want to be on the table simply leaves, and the
-- engine's per-tick guard ends the attempt where they left rather than
-- at its wake tick.
t.messages(surgeon)
t.messages(patient)
t.drag(surgeon, 2, 1, t.body_target(surgeon, patient), 2, 2, table_id)
t.run_ticks(2)
px, py = t.pos(patient)
assert(px == 2 and py == 1, "two ticks in, nothing has happened yet")
assert(assert(t.body(patient)).posture == "standing", "nobody is lying down yet")
assert(said(surgeon, "start laying"), "but the surgeon was told it started")
assert(said(patient, "starts laying you out on the operating table"), "and the patient was warned")
t.move(patient, "east")
t.run_ticks(8)
t.move(patient, "east")
t.run_ticks(8)
assert(t.pos(patient) >= 4, "the patient walked out of arm's reach")
t.run_ticks(LAY_TICKS)
assert(assert(t.body(patient)).posture == "standing", "and was never laid out")
assert(#t.ledger_rows("DoAfterInterrupted") > 0, "the record says it was interrupted")

-- ---- in reach, and waited out: the drag lands -----------------------
t.move(patient, "west")
t.run_ticks(8)
t.move(patient, "west")
t.run_ticks(8)
assert(t.pos(patient) == 2, "back beside the surgeon")
local walked_in = t.seen(surgeon, patient).facing
t.messages(surgeon)
t.messages(patient)
t.drag(surgeon, 2, 1, t.body_target(surgeon, patient), 2, 2, table_id)
t.run_ticks(LAY_TICKS)
px, py = t.pos(patient)
assert(px == 2 and py == 2, "the patient is on the table: " .. px .. "," .. py)
assert(assert(t.body(patient)).posture == "lying", "lying on it")
assert(said(surgeon, "operating table"), "and the surgeon is told so")
assert(said(patient, "lays you out on the operating table"), "and the patient hears it land")

-- ...keeping the facing they walked in with. The
-- assertion is on what the WIRE carried, which is what a viewer draws.
assert(
    t.seen(surgeon, patient).facing == walked_in,
    "an unaimed table leaves the patient's own facing"
)

-- ---- and that is what surgery wanted --------------------------------
-- The standing patient was refused with not_lying; laid out here, the
-- same swing parks an incision instead. The jumpsuit is off first
-- because a covered chest is the OTHER refusal.
t.unequip(patient, "uniform")
t.run_ticks(2)
t.click(surgeon, 1, 1, assert(t.target_at(surgeon, 1, 1, "scalpel")))
t.run_ticks(2)
t.click(surgeon, 2, 2, t.body_target(surgeon, patient))
t.run_ticks(4)
assert(#t.ledger_rows("DoAfterStarted") > 0, "the incision parked: the patient is lying down")
assert(not said(surgeon, "lying down"), "and nothing refused it for posture")
assert(#t.script_errors() == 0, "the first theater scenario ran without script errors")

-- =====================================================================
-- Edge cases: busy lock, pull release (preserving outgoing pull),
-- living and corpse occupancy refusal, and self-lay.
-- =====================================================================
local EDGE_ARENA = [==[(
    name: "theater edges",
    legend: { ' ': (composition: (substrate: Named("space"))), '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [ "######", "#....#", "#....#", "######" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 1, "player_spawn", { "jobs": "engineer" }),
                (2, 2, "optable"),
                (1, 2, "optable"),
                (3, 2, "locker"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==]

t.world(EDGE_ARENA, 0)
local medic = t.join("medic")
local subject = t.join("assistant")
local bystander = t.join("engineer")
t.run_ticks(3)

local east_table = assert(t.target_at(medic, 2, 2, "optable"))
local west_table = assert(t.target_at(medic, 1, 2, "optable"))

-- ---- busy lock & incoming pull release during transfer --------------
-- Medic pulls subject, starts laying them on the east table, and tries
-- a second drag while already laying: the busy lock refuses the repeat,
-- and the original lay lands while releasing the incoming pull.
t.pull(medic, 2, 1, t.body_target(medic, subject))
t.tick()
assert(#t.ledger_rows("PullStarted") == 1, "medic took hold of subject")
t.messages(medic)
t.drag(medic, 2, 1, t.body_target(medic, subject), 2, 2, east_table)
t.run_ticks(2)
t.drag(medic, 2, 1, t.body_target(medic, subject), 2, 2, east_table)
t.tick()
assert(said(medic, "Your hands are already busy."), "a second lay while busy is refused")
t.run_ticks(LAY_TICKS)
local sx2, sy2 = t.pos(subject)
assert(sx2 == 2 and sy2 == 2, "the original lay still moved subject onto the table")
assert(assert(t.body(subject)).posture == "lying", "and laid them down")
assert(#t.ledger_rows("PullEnded") == 1, "laying released the incoming pull on subject")

-- ---- already on the table: incoming pull drops, outgoing pull stays -
t.rest(subject, false)
t.run_ticks(2)
assert(assert(t.body(subject)).posture == "standing", "subject stood back up on the table")
local locker = assert(t.target_at(subject, 3, 2, "locker"))
t.pull(subject, 3, 2, locker)
t.tick()
t.pull(medic, 2, 2, t.body_target(medic, subject))
t.tick()
assert(#t.ledger_rows("PullStarted") == 3, "both outgoing and incoming pulls are active")
t.drag(medic, 2, 2, t.body_target(medic, subject), 2, 2, east_table)
t.run_ticks(LAY_TICKS)
assert(assert(t.body(subject)).posture == "lying", "already-on-table drag lays subject down")
assert(#t.ledger_rows("PullEnded") == 2, "only the incoming pull on subject ended")
t.stop_pull(subject)
t.tick()
assert(#t.ledger_rows("PullEnded") == 3, "subject's outgoing pull on the locker survived the lay")

-- ---- adjacent tile: transfer keeps outgoing pull, drops incoming ----
t.rest(subject, false)
t.run_ticks(2)
assert(assert(t.body(subject)).posture == "standing", "subject stood up to step off the table")
t.move(subject, "north")
t.run_ticks(8)
local sx3, sy3 = t.pos(subject)
assert(sx3 == 2 and sy3 == 1, "subject stepped onto the adjacent tile off the table")
t.pull(subject, 3, 2, locker)
t.tick()
t.pull(medic, 2, 1, t.body_target(medic, subject))
t.tick()
assert(#t.ledger_rows("PullStarted") == 5, "both outgoing and incoming pulls are active off-table")
t.drag(medic, 2, 1, t.body_target(medic, subject), 2, 2, east_table)
t.run_ticks(LAY_TICKS)
sx3, sy3 = t.pos(subject)
assert(sx3 == 2 and sy3 == 2, "adjacent-tile drag transferred subject onto the table")
assert(assert(t.body(subject)).posture == "lying", "and laid them down after transfer completion")
assert(#t.ledger_rows("PullEnded") == 4, "only medic's incoming pull on subject ended")
t.stop_pull(subject)
t.tick()
assert(#t.ledger_rows("PullEnded") == 5, "subject's outgoing pull on the locker survived the adjacent lay")

-- ---- living and corpse occupancy refusal ----------------------------
-- Subject stays on the east table while bystander tries to be laid on it.
t.move(medic, "east")
t.run_ticks(8)
assert(t.pos(medic) == 2, "medic stands beside both east table and bystander")
t.messages(medic)
t.drag(medic, 3, 1, t.body_target(medic, bystander), 2, 2, east_table)
t.run_ticks(2)
assert(said(medic, "There is no room."), "a living body on the table refuses another lay")
local bx, by = t.pos(bystander)
assert(bx == 3 and by == 1, "bystander stayed off the occupied table")

-- Kill subject in place on the table: corpses also occupy the table.
t.set_health(subject, { brute = 200 })
t.run_ticks(2)
local corpse_here = t.bodies_at(2, 2)
assert(#corpse_here == 1 and corpse_here[1].animate == false, "subject is now a corpse on the table")
t.messages(medic)
t.drag(medic, 3, 1, t.body_target(medic, bystander), 2, 2, east_table)
t.run_ticks(2)
assert(said(medic, "There is no room."), "a corpse on the table still refuses another lay")
bx, by = t.pos(bystander)
assert(bx == 3 and by == 1, "bystander still did not stack onto the corpse")

-- ---- self-lay: no duplicate target warning --------------------------
t.move(medic, "west")
t.run_ticks(8)
assert(t.pos(medic) == 1, "medic stands beside the empty west table")
t.messages(medic)
t.drag(medic, 1, 1, t.body_target(medic, medic), 1, 2, west_table)
t.run_ticks(LAY_TICKS)
local mx, my = t.pos(medic)
assert(mx == 1 and my == 2, "medic laid themselves onto the empty west table")
assert(assert(t.body(medic)).posture == "lying", "self-lay rests the actor")
local self_lines = table.concat(t.messages(medic), " || ")
assert(self_lines:find("You lay ", 1, true) ~= nil, "self-lay sends the done line")
assert(
    self_lines:find("starts laying you out", 1, true) == nil
        and self_lines:find("lays you out", 1, true) == nil,
    "self-lay skips the second-party target warnings"
)
assert(#t.script_errors() == 0, "all optable edge cases ran without script errors")

print("optable: drag, wait, busy lock, pull release, occupancy, self-lay, and surgery verified")
