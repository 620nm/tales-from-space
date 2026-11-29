-- Role-admission audit rows: one `lunatic/tfs:joined_job` ledger row per
-- body natively admitted under a role tag (`player.join.done`, the engine's
-- `sim/body_admission.rs` and `sim/connect.rs`).
local join_board = require("@lib/crew/join_board")
local roles = require("@lib/crew/roles")

local admission_record = {}

function admission_record.record(body: Handle, mind: Mind?, role_id: string): ()
    if roles.by_id[role_id] == nil then
        return
    end
    if mind ~= nil and mind.vars[join_board.ROLE_VAR] ~= role_id then
        mind.vars[join_board.ROLE_VAR] = role_id
    end
    sim.ledger.record({
        kind = "lunatic/tfs:joined_job",
        fields = { body = body, mind = mind, job = role_id },
    })
    join_board.refresh_if_changed()
end

function admission_record.install(behavior: Definition): ()
    behavior:handle("player.join.done", { kind = "react" }, function(ev: PlayerJoinDonePayload)
        if ev.outcome ~= "completed" or ev.body == nil or ev.tag == nil then
            return
        end
        admission_record.record(ev.body, ev.body.mind, ev.tag)
    end)
end

return admission_record
