-- The durations of a shuttle trip, in seconds.
-- tg cites: tgstation/code/modules/shuttle/mobile_port/mobile_port.dm and
-- tgstation/code/__DEFINES/shuttles.dm.
local timings = {}

-- Simulation seconds from first crew spawn, including the two staging wakes.
export type DepartureTimes = {
    inbound_seconds: number,
    dock_seconds: number,
    outbound_seconds: number,
    leave_seconds: number,
}

-- The two legs of a flight, along the paths of content/regions/motions.ron. The
-- landing lasts at least as long as its warning.
timings.TAKEOFF_SECONDS = 5
timings.LANDING_SECONDS = 10
-- A steered ship that sets down slides the last part of a tile in this time.
timings.EASE_SECONDS = 1.5
-- Engines start this long before a scheduled launch (mobile_port.dm:28).
timings.IGNITION_SECONDS = 5.5
-- Notice given at the pad before a landing (SHUTTLE_RIPPLE_TIME, shuttles.dm:49).
timings.LANDING_WARNING_SECONDS = 10
-- The engines reach the ground this long before a landing, and grow to full
-- strength over the same time (content/wind_sources.luau).
timings.LANDING_BLAST_SECONDS = 6
-- The pad's outline repeats this often until the ship is down.
timings.MARKING_PULSE_SECONDS = 2
-- A standing rider is floored this long at each end (mobile_port.dm:48-51).
timings.JOLT_SECONDS = 0.3
-- The starting clip plays this long before a launch, and the arrival clip this
-- long before a landing (emergency.dm:211-228, HYPERSPACE_END_TIME).
timings.BEGIN_SOUND_SECONDS = 5
timings.ARRIVE_SOUND_SECONDS = 0.5
-- The soonest a console can answer a move: a timer fires a tick after it is set.
timings.CUE_SECONDS = 0.05
-- Between attempts at a refused move. tg waits 2 s (mobile_port.dm:465-466).
-- Ours is also one rise and fall of the hovering ship.
timings.RETRY_SECONDS = 3
-- The doors are ordered shut before the launch and looked at after each of these.
-- A swing takes 0.6 s, so even a door opened again at the first look is shut, and
-- the ship leaves on its tick whatever the doors do.
local SEAL_LOOKS: { number } = { 0.75, 0.5, 0.25 }
timings.SEAL_LOOKS = table.freeze(SEAL_LOOKS)
timings.SEAL_SECONDS = SEAL_LOOKS[1] + SEAL_LOOKS[2] + SEAL_LOOKS[3]
-- A door that would not shut is ordered again this often.
timings.DOOR_RETRY_SECONDS = 1
-- A refused landing is tried this often before the ship goes to its other
-- berth: for a reason that cannot pass by itself, and for one that can.
timings.LANDING_TRIES = 3
timings.PATIENT_LANDING_TRIES = 10
-- How often a ship without a map to fly on looks for one.
timings.SKY_SECONDS = 0.5
-- A ship that is down gives up the map it flew on this much later: the engine
-- looks through the whole world for what is on it, and the landing tick is full.
timings.SHED_SECONDS = 0.25
-- A gangway or hatch bolt answers within this time.
timings.BOLT_SECONDS = 0.25
-- One pump stroke of the tanker.
timings.STROKE_SECONDS = 1.5
-- B normally boards for three minutes and leaves two minutes before shift end.
-- The five-minute arrival notice replaces the matching shift warning.
local DOCK_BEFORE_END_SECONDS = 5 * 60
local LEAVE_BEFORE_END_SECONDS = 2 * 60
timings.NOTICE_BEFORE_END_SECONDS = DOCK_BEFORE_END_SECONDS + 5 * 60
local INBOUND_LEAD_SECONDS = 20
local OUTBOUND_LEAD_SECONDS = 10
-- How often a scheduled ship looks for the first person in the round.
timings.EXPECT_SECONDS = 1
-- First departure of each scheduled service after that person is in.
local FIRST_DEPARTURE_SECONDS: { [string]: number } = { a = 9, c = 19 }
timings.FIRST_DEPARTURE_SECONDS = table.freeze(FIRST_DEPARTURE_SECONDS)

-- Even the shortest shift leaves one launch cue for initial staging and
-- another for boarding before the next wake. Neither flight is shortened.
function timings.departures(total_seconds: number): DepartureTimes
    local dock = math.max(
        total_seconds - DOCK_BEFORE_END_SECONDS,
        INBOUND_LEAD_SECONDS + timings.BEGIN_SOUND_SECONDS
    )
    local leave = math.max(
        total_seconds - LEAVE_BEFORE_END_SECONDS,
        dock + OUTBOUND_LEAD_SECONDS + timings.BEGIN_SOUND_SECONDS
    )
    return {
        inbound_seconds = dock - INBOUND_LEAD_SECONDS,
        dock_seconds = dock,
        outbound_seconds = leave - OUTBOUND_LEAD_SECONDS,
        leave_seconds = leave,
    }
end

return table.freeze(timings)
