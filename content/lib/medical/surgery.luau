-- Facade for Tales from Space surgical procedures, choice window UI,
-- message/transfer registration, and operating computer data projection.
local action_rules = require("@lib/action_rules")
local catalog = require("@lib/medical/surgery_catalog")
local execution = require("@lib/medical/surgery_execution")
local tools = require("@lib/medical/surgery_tools")
local types = require("@lib/medical/surgery_types")

local surgery = {}

export type ToolProps = types.ToolProps
export type ImplementSpec = types.ImplementSpec
export type Operation = types.Operation

local CHOICE_CHANNEL = "surgery"

type ChoiceContext = {
    patient: Handle,
    zone: string,
    implement: Handle?,
    serial: number,
}

type ChoiceRow = {
    id: string,
    op: string,
    socket: string?,
    organ_name: string?,
}

local OP_PLACEHOLDERS: { string } = { "patient", "zone" }
table.freeze(OP_PLACEHOLDERS)
local REPAIR_PLACEHOLDERS: { string } = { "organ", "patient" }
table.freeze(REPAIR_PLACEHOLDERS)
local SELF_PLACEHOLDERS: { string } = { "zone" }
table.freeze(SELF_PLACEHOLDERS)

local MESSAGE_DEFS: { { key: string, placeholders: { string } } } = {
    { key = "lunatic/tfs:lib.surgery.msg.failure_bypass", placeholders = { "patient" } },
    { key = "lunatic/tfs:lib.surgery.msg.failure_head_stab", placeholders = { "patient" } },
    { key = "lunatic/tfs:lib.surgery.msg.pain_cut", placeholders = { "zone" } },
    { key = "lunatic/tfs:lib.surgery.msg.pain_burn", placeholders = { "zone" } },
    { key = "lunatic/tfs:lib.surgery.msg.pain_organ", placeholders = { "zone" } },
    { key = "lunatic/tfs:lib.surgery.msg.pain_mechanic", placeholders = { "zone" } },
    { key = "lunatic/tfs:lib.surgery.msg.revival_success", placeholders = { "patient" } },
    { key = "lunatic/tfs:lib.surgery.msg.revival_failed", placeholders = { "patient" } },
    { key = "lunatic/tfs:lib.surgery.msg.tend_covered_note", placeholders = { "patient" } },
}
for _, def in MESSAGE_DEFS do
    table.freeze(def.placeholders)
    table.freeze(def)
end
table.freeze(MESSAGE_DEFS)

local next_choice_serial = 0
local open_choice_ctx: { [string]: ChoiceContext } = {}

function surgery.reset(): ()
    next_choice_serial = 0
    open_choice_ctx = {}
    execution.reset()
end

function surgery.register(): ()
    for _, def in MESSAGE_DEFS do
        sim.define("message", def.key, { placeholders = def.placeholders })
    end
    for _, op in catalog.operations() do
        local prefix = "lunatic/tfs:lib.surgery.op." .. op.id .. "."
        local pre_success = if op.organ == "repair"
            then REPAIR_PLACEHOLDERS
            elseif op.self_only then SELF_PLACEHOLDERS
            else OP_PLACEHOLDERS
        local failure = if op.self_only then SELF_PLACEHOLDERS else OP_PLACEHOLDERS
        sim.define("message", prefix .. "preop", { placeholders = pre_success })
        sim.define("message", prefix .. "success", { placeholders = pre_success })
        sim.define("message", prefix .. "failure", { placeholders = failure })
    end
    sim.handle("entity.transfer.done", { kind = "react", issued_by_me = true }, execution.on_transfer_done)
end

local function open_choices(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    implement: Handle?,
    candidates: { types.Candidate }
): ()
    local surgeon_key = tostring(surgeon)
    local prior = open_choice_ctx[surgeon_key]
    if prior ~= nil and prior.patient.alive == true then
        ui.close_all({ owner = prior.patient, channel = CHOICE_CHANNEL, viewer = surgeon })
    end
    local parts = sim.parts(patient)
    local part = if parts ~= nil then parts[zone] else nil
    next_choice_serial += 1
    local serial = next_choice_serial
    open_choice_ctx[surgeon_key] = {
        patient = patient,
        zone = zone,
        implement = implement,
        serial = serial,
    }
    local prefix = zone .. ":" .. serial .. ":"
    local rows: { ChoiceRow } = {}
    for _, c in candidates do
        rows[#rows + 1] = {
            id = prefix .. c.id,
            op = c.op.id,
            socket = c.socket,
            organ_name = c.organ_name,
        }
    end
    ui.open({
        viewer = surgeon,
        owner = patient,
        channel = CHOICE_CHANNEL,
        view = {
            kind = "surgery_choices",
            patient = patient.name or "",
            zone = zone,
            zone_label = if part ~= nil then part.label else zone,
            choices = rows,
        },
        actions = { operate = 96 },
    })
end

local function dispatch(surgeon: Handle, patient: Handle, implement: Handle?): boolean
    local zone = sim.zone(surgeon)
    if zone == nil then
        return false
    end
    local props = tools.props(if implement ~= nil then implement.prototype else nil)
    local is_surgical = props ~= nil and props.surgical == true

    if execution.is_busy(surgeon) then
        local active_candidates =
            catalog.collect_candidates(surgeon, patient, zone, implement, false, false)
        if is_surgical or #active_candidates > 0 then
            sim.message.send({
                recipient = surgeon,
                message = sim.msg("lunatic/tfs:lib.surgery.already_operating", {}),
            })
            return true
        end
        return false
    end

    local candidates, blocked_by_organs =
        catalog.collect_candidates(surgeon, patient, zone, implement, false, false)
    if #candidates == 0 then
        if implement ~= nil and is_surgical and props ~= nil then
            local key = catalog.diagnose_refusal(
                surgeon,
                patient,
                zone,
                implement,
                props,
                blocked_by_organs
            )
            sim.message.send({ recipient = surgeon, message = sim.msg(key, {}) })
            return true
        end
        if implement ~= nil and blocked_by_organs then
            sim.message.send({
                recipient = surgeon,
                message = sim.msg("lunatic/tfs:lib.surgery.limb_organs_present", {}),
            })
            return true
        end
        return false
    end
    if #candidates == 1 then
        execution.start(surgeon, patient, zone, implement, candidates[1])
        return true
    end
    open_choices(surgeon, patient, zone, implement, candidates)
    return true
end

function surgery.on_attack_swing(surgeon: Handle, patient: Handle, implement: Handle?): boolean
    return dispatch(surgeon, patient, implement)
end

function surgery.on_self_click(actor: Handle): boolean
    return dispatch(actor, actor, tools.active_held(actor))
end

function surgery.on_choice_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= CHOICE_CHANNEL or ev.action ~= "operate" or type(ev.value) ~= "string" then
        return { replaced = false }
    end
    local surgeon = ev.actor
    local patient = ev.subject
    local raw_pick = ev.value
    local surgeon_key = tostring(surgeon)
    ui.close_all({ owner = patient, channel = CHOICE_CHANNEL, viewer = surgeon })
    local pick_zone, pick_serial, pick_id = string.match(raw_pick, "^([^:]+):(%d+):(.+)$")
    local ctx = open_choice_ctx[surgeon_key]
    if
        ctx == nil
        or pick_zone == nil
        or pick_serial == nil
        or pick_id == nil
        or ctx.patient ~= patient
        or tostring(ctx.serial) ~= pick_serial
        or ctx.zone ~= pick_zone
    then
        return true
    end
    open_choice_ctx[surgeon_key] = nil
    if execution.is_busy(surgeon) then
        sim.message.send({
            recipient = surgeon,
            message = sim.msg("lunatic/tfs:lib.surgery.already_operating", {}),
        })
        return true
    end
    local implement = tools.active_held(surgeon)
    local zone = sim.zone(surgeon)
    if implement ~= ctx.implement or zone == nil or zone ~= pick_zone then
        return true
    end
    local candidates = catalog.collect_candidates(surgeon, patient, zone, implement, false, false)
    for _, candidate in candidates do
        if candidate.id == pick_id then
            execution.start(surgeon, patient, zone, implement, candidate)
            return true
        end
    end
    return true
end

function surgery.console_ops(): { types.ConsoleOp }
    return catalog.console_ops()
end

function surgery.clothing_covers(): { [string]: { string } }
    return tools.clothing_covers()
end

function surgery.zones_for(actor: Handle): { { id: string, label: string } }
    return catalog.zones_for(actor)
end

function surgery.tool_actions(proto_id: string): { action_rules.Action }
    return tools.tool_actions(proto_id)
end

return surgery
