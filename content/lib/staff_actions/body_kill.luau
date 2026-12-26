-- Staff kill: stop a body where it stands, as tg's `death()` does. The
-- body stops acting, its vital organs fail (the latch that keeps a corpse
-- dead, `bodies/human.luau`), and its facts are set again over whatever
-- the failures' own life-line handlers wrote.
local body_kill = {}

local VITAL_TAGS = { "heart", "brain" }
table.freeze(VITAL_TAGS)

local function stop(body: Handle): ()
    sim.body.set_facts({ entity = body, facts = { animate = false, controllable = false } })
end

local function kill(ev: StaffActionPayload): boolean | { refused: string }
    local body = ev.target
    if body == nil then
        return { refused = "lunatic/tfs:staff.not_a_body" }
    end
    local snap = sim.body.read(body)
    if snap == nil then
        return { refused = "lunatic/tfs:staff.not_a_body" }
    end
    stop(body)
    if snap.properties.deceased ~= nil then
        sim.body.set_property({ entity = body, property = "deceased", value = 1 })
    end
    local sockets = sim.sockets(body)
    local heart = if sockets ~= nil then sockets.heart else nil
    if heart ~= nil and heart.seated ~= false then
        sim.component.set_condition({
            host = body,
            selector = "heart",
            condition = "arrested",
            held = true,
        })
    end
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
