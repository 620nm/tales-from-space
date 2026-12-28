-- A playtester enters under a generated name with the selected crew role
-- or the mode's default. Both modes use the same crew roster and spawn rules.
local crew_names = require("@lib/crew/names")
local join_board = require("@lib/crew/join_board")
local map_markers = require("@lib/map_markers")
local roles = require("@lib/crew/roles")

local playtest_entry = {}

type Entry = { assignments: { PlaytestAssignment } }

local STREAM = "playtest_entry.name"
local NO_SPAWN_POINT = "lunatic/tfs:lib.playtest_entry.no_spawn_point"

-- Participants an assignment was answered for this round, by player
-- key: at join-done, one still bodiless whose spawn ask answered
-- empty gets the words for it instead of silence.
local attempted: { [string]: boolean } = {}

local function roll(count: number): number
    return math.min(count, math.floor(sim.random(STREAM) * count) + 1)
end

local function generated_name(): string
    local given = crew_names.given[roll(#crew_names.given)]
    return given .. " " .. crew_names.family[roll(#crew_names.family)]
end

local function on_join(ev: ParticipantJoinDonePayload): ()
    local player = ev.participant
    local key = player.key
    local was_attempted = attempted[key] == true
    attempted[key] = nil
    if not was_attempted or player.body ~= nil or not map_markers.take_spawn_refusal(key) then
        return
    end
    local mind = player.mind
    if mind ~= nil then
        sim.message.notify({ audience = mind, message = sim.msg(NO_SPAWN_POINT, {}) })
    end
end

-- With no selection, a nil default uses the mode's outfit without a job.
-- round.spawn checks the markers on the instance the player is entering.
function playtest_entry.install(behavior: Definition, default_job: string?): ()
    local function assign(ev: RoundPlaytestAssignPayload): Entry
        local job = ev.playtest_role or default_job
        if job ~= nil and roles.by_id[job] == nil then
            return { assignments = {} }
        end
        -- Posted maps share the round's one AI console.
        if job == "ai" and join_board.role_full_for(job, ev.participant.mind) then
            return { assignments = {} }
        end
        local assignment: PlaytestAssignment = {
            participant = ev.participant,
            name = generated_name(),
            kit = job,
            tag = job,
        }
        attempted[ev.participant.key] = true
        return { assignments = { assignment } }
    end

    behavior:handle("round.playtest_assign", { kind = "transform", route = "lifecycle" }, assign)
    behavior:handle("participant.join.done", { kind = "react" }, on_join)
end

return playtest_entry
