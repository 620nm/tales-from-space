-- Staff gib: strip a body's gear, sever its organs and limbs, mint its extra
-- remains, unseat its Mind and remove the body (`lib/body_ops.luau`).
local body_ops = require("@lib/body_ops")

local body_gib = {}

local function gib(ev: StaffActionPayload): boolean | { refused: string }
    local body = ev.target
    if body == nil or sim.body.read(body) == nil then
        return { refused = "lunatic/tfs:staff.not_a_body" }
    end
    local outcome = body_ops.gib(body, { cause = "staff_gib", epitaph = "lunatic/tfs:afterlife.gibbed" })
    if not outcome.ok then
        return { refused = outcome.refused or "lunatic/tfs:staff.not_a_body" }
    end
    return true
end

function body_gib.register(): ()
    local action = sim.define("staff_action", "lunatic/tfs:body_gib", {
        requires = "tfs_staff.gib",
        label_key = "lunatic/tfs:staff.gib",
        description_key = "lunatic/tfs:staff.gib_help",
        group = "body",
        confirm = true,
        target = "entity",
    })
    action:handle("staff.action", { kind = "replace" }, gib)
end

return body_gib
