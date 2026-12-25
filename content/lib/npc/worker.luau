-- Behaviors for the engineering service_worker and capability probe mobs.
-- Each binds access.derive so doors evaluate their real carried/held access;
-- service_worker alone holds station.engineering through its body access.
local actor_access = require("@lib/access/actor_access")

local worker = {}

local ENGINEERING_ACCESS = "station.engineering"

local function grant_engineering_access(body: Handle): ()
    sim.access.hold({
        holder = body,
        set = sim.access.of(ENGINEERING_ACCESS),
    })
end

local function on_worker_spawn(ev: BodySpawnDonePayload): ()
    grant_engineering_access(ev.body)
end

local function on_worker_attached(ev: ControlAttachedPayload): ()
    grant_engineering_access(ev.body)
end

function worker.register(): ()
    local svc = sim.define("behavior", "lunatic/tfs:service_worker", {
        prototype = "service_worker",
    })
    svc:handle("access.derive", { kind = "transform" }, actor_access.derive)
    svc:handle("body.spawn.done", { kind = "react", route = "lifecycle" }, on_worker_spawn)
    svc:handle("control.attached", { kind = "react" }, on_worker_attached)

    for _, probe_id in { "security_probe", "warden_probe" } do
        local probe = sim.define("behavior", "lunatic/tfs:" .. probe_id, {
            prototype = probe_id,
        })
        probe:handle("access.derive", { kind = "transform" }, actor_access.derive)
    end
end

return worker
