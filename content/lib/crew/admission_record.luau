-- Job-admission audit rows: one `lunatic/tfs:joined_job` ledger row per
-- body admitted under a job (`player.join.done`, the engine's `sim/jobs.rs`
-- and `sim/connect.rs`).
local join_board = require("@lib/crew/join_board")

local admission_record = {}

local JOBS = { "assistant", "captain", "engineer", "medic", "security" }
local installed = false
local active_jobs: { [string]: boolean } = {}

function admission_record.record(ev: PlayerJoinDonePayload, job_id: string): ()
    if ev.outcome ~= "completed" or ev.body == nil or not active_jobs[job_id] then
        return
    end
    local mind = ev.body.mind
    if mind ~= nil and mind.vars[join_board.ROLE_VAR] ~= job_id then
        mind.vars[join_board.ROLE_VAR] = job_id
    end
    sim.ledger.record({
        kind = "lunatic/tfs:joined_job",
        fields = { body = ev.body, mind = mind, job = job_id },
    })
    join_board.refresh_if_changed()
end

function admission_record.install(job_id: string): ()
    active_jobs[job_id] = true
    local behavior = sim.define("behavior", "lunatic/tfs:" .. job_id .. "_admission", {
        prototype = job_id,
    })
    behavior:handle("player.join.done", { kind = "react" }, function(ev: PlayerJoinDonePayload)
        admission_record.record(ev, job_id)
    end)
end

-- `content/jobs/*.luau` run only in the prototype decoder (no `sim`); both
-- gamemodes load into one ScriptHost runtime, so `install_all` binds once.
function admission_record.install_all(): ()
    if installed then
        return
    end
    installed = true
    for _, job_id in ipairs(JOBS) do
        admission_record.install(job_id)
    end
end

return admission_record
