-- Staff possess: seat the operator's current Mind into a possessable NPC
-- body, suspending its program immediately without inheriting its grants.
local body_possess = {}

local function possess(ev: StaffActionPayload): boolean | { refused: string }
    local operator = ev.operator
    local body = ev.target
    if body == nil or sim.body.read(body) == nil then
        return { refused = "lunatic/tfs:staff.not_a_body" }
    end
    local mind: Mind? = nil
    local from_ref: EntityRef? = if ev.args ~= nil then ev.args.from else nil
    if operator ~= nil then
        if from_ref ~= nil then
            local from = sim.resolve(from_ref)
            if from == nil or operator.body == nil or from ~= operator.body then
                return { refused = "lunatic/tfs:staff.not_operator_body" }
            end
        end
        mind = operator.mind
    elseif from_ref ~= nil then
        local from = sim.resolve(from_ref)
        if from ~= nil then
            mind = from.mind
        end
    end
    if mind == nil then
        return { refused = "lunatic/tfs:staff.no_mind" }
    end
    local ok = sim.control.possess({ mind = mind, entity = body })
    if not ok then
        return { refused = "lunatic/tfs:staff.not_possessable" }
    end
    return true
end

function body_possess.register(): ()
    local action = sim.define("staff_action", "lunatic/tfs:body_possess", {
        requires = "tfs_staff.possess",
        label_key = "lunatic/tfs:staff.possess",
        description_key = "lunatic/tfs:staff.possess_help",
        group = "body",
        confirm = false,
        target = "entity",
        args = {
            from = { type = "entity", optional = true },
        },
    })
    action:handle("staff.action", { kind = "replace" }, possess)
end

return body_possess
