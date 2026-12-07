-- Staff kill: stop a body where it stands, as tg's `death()` does. The
-- body stops acting, its vital organs fail (the latch that keeps a corpse
-- dead, `bodies/human.luau`), and its facts are set again over whatever
-- the failures' own life-line handlers wrote.
local body_kill = {}

local VITAL_TAGS = { "heart", "brain" }

local function stop(body: Handle): ()
    sim.body.set_facts({ entity = body, facts = { animate = false, controllable = false } })
end

local function kill(ev: StaffActionPayload): boolean | { refused: string }
    local body = ev.target
    if body == nil or sim.body.read(body) == nil then
        return { refused = "lunatic/tfs:staff.not_a_body" }
    end
    stop(body)
    for _, tag in VITAL_TAGS do
        sim.component.fail({ host = body, selector = { tag = tag } })
    end
    stop(body)
    return true
end

function body_kill.register(): ()
    local action = sim.define("staff_action", "lunatic/tfs:body_kill", {
        requires = "tfs_staff.kill",
        label_key = "lunatic/tfs:staff.kill",
        description_key = "lunatic/tfs:staff.kill_help",
        group = "body",
        confirm = true,
        target = "entity",
    })
    action:handle("staff.action", { kind = "replace" }, kill)
end

return body_kill
