-- Role-admission audit rows: one `lunatic/tfs:joined_job` ledger row per
-- body natively admitted under a role tag (`player.join.done`, the engine's
-- `sim/body_admission.rs` and `sim/connect.rs`).
local crew_record = require("@lib/crew/crew_record")
local join_board = require("@lib/crew/join_board")
local roles = require("@lib/crew/roles")
local arrivals = require("@lib/shuttles/arrivals")

local admission_record = {}

function admission_record.record(body: Handle, mind: Mind?, role_id: string): ()
    if roles.by_id[role_id] == nil then
        return
    end
    if mind ~= nil and join_board.role_of(mind) ~= role_id then
        join_board.set_role(mind, role_id)
    end
    crew_record.record_role(mind, role_id)
    crew_record.record_body(body, nil)
    sim.ledger.record({
        kind = "lunatic/tfs:joined_job",
        fields = { body = body, mind = mind, job = role_id },
    })
    join_board.refresh_if_changed()
end

function admission_record.install(behavior: Definition): ()
    behavior:handle("player.join.done", { kind = "react" }, function(ev: PlayerJoinDonePayload)
        if ev.result ~= "done" or ev.body == nil then
            return
        end
        arrivals.buckle(ev.body)
        if ev.tag ~= nil then
            admission_record.record(ev.body, ev.body.mind, ev.tag)
        end
    end)
end

return admission_record
