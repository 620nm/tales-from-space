-- Round-local crew record: tracks each minded crewman's name, assigned
-- role, blood type and donor DNA, and renders the crew records window
-- opened from any crew ID card (`items/gear/id_*.luau`).
local areas = require("@lib/areas")
local blood_identity = require("@lib/blood_identity")
local roles = require("@lib/crew/roles")
local ui_label = require("@lib/ui_label")

local crew_record = {}

export type CrewRecordEntry = {
    mind: Mind,
    name: string,
    role: string?,
    blood_type: number?,
    dna: number?,
    order: number,
}

export type CrewRecordSnapshot = {
    name: string,
    role: string?,
    blood_type: number?,
    blood_type_name: string?,
    dna: number?,
    area: string?,
}

type MindBodyPair = {
    mind: Mind,
    body: Handle,
}

crew_record.CHANNEL = "crew_record"

-- Matches `ui/documents.ts` `dataRows`'s 32-row plain-script slice cap.
local MAX_DISPLAY_ROWS = 32
local TITLE_KEY = "lunatic/tfs:ui.crew_record.title"
local EMPTY_KEY = "lunatic/tfs:ui.crew_record.empty"
local ENTRY_KEY = "lunatic/tfs:ui.crew_record.entry"
local ENTRY_IN_AREA_KEY = "lunatic/tfs:ui.crew_record.entry_in_area"
local ENTRY_UNTYPED_KEY = "lunatic/tfs:ui.crew_record.entry_untyped"
local ENTRY_UNTYPED_IN_AREA_KEY = "lunatic/tfs:ui.crew_record.entry_untyped_in_area"
local UNASSIGNED_ROLE_KEY = "lunatic/tfs:ui.crew_record.role_unassigned"

local records: { CrewRecordEntry } = {}
local records_by_identity: { [blood_identity.DonorIdentity]: CrewRecordEntry } = {}
local next_order = 0
local round_ended = false

local function find_entry(mind: Mind): CrewRecordEntry?
    for _, entry in records do
        if entry.mind == mind then
            return entry
        end
    end
    return nil
end

local function ensure_entry(
    mind: Mind,
    current_identity: blood_identity.DonorIdentity?
): CrewRecordEntry
    if current_identity ~= nil then
        local hinted = records_by_identity[current_identity]
        if hinted ~= nil and hinted.mind == mind then
            hinted.name = mind.name
            return hinted
        end
    end
    local existing = find_entry(mind)
    if existing ~= nil then
        existing.name = mind.name
        if current_identity ~= nil then
            records_by_identity[current_identity] = existing
        end
        return existing
    end
    next_order += 1
    local created: CrewRecordEntry = {
        mind = mind,
        name = mind.name,
        role = nil,
        blood_type = nil,
        dna = nil,
        order = next_order,
    }
    records[#records + 1] = created
    if current_identity ~= nil then
        records_by_identity[current_identity] = created
    end
    return created
end

local function sorted_records(): { CrewRecordEntry }
    local out = table.create(#records) :: { CrewRecordEntry }
    for index, entry in records do
        if not round_ended then
            entry.name = entry.mind.name
        end
        out[index] = entry
    end
    table.sort(out, function(left: CrewRecordEntry, right: CrewRecordEntry): boolean
        if left.name ~= right.name then
            return left.name < right.name
        end
        return left.order < right.order
    end)
    return out
end

local function role_label_arg(role_id: string?): { [string]: any }
    local spec = if role_id ~= nil then roles.by_id[role_id] else nil
    local key = if spec ~= nil then spec.label else UNASSIGNED_ROLE_KEY
    return { ref = { pack = key } }
end

local function current_mind_bodies(): { MindBodyPair }
    local out: { MindBodyPair } = {}
    if sim == nil or round_ended then
        return out
    end
    for _, mind in sim.query.minds({ current = true }) do
        local player = mind.player
        local body = if player ~= nil then player.body else nil
        if body == nil or not body.alive then
            local prior = mind.prior
            if prior ~= nil and prior.alive then
                body = prior
            else
                body = nil
            end
        end
        if body ~= nil then
            out[#out + 1] = { mind = mind, body = body }
        end
    end
    return out
end

local function body_for_mind(pairs: { MindBodyPair }, mind: Mind): Handle?
    for _, pair in pairs do
        if pair.mind == mind then
            return pair.body
        end
    end
    return nil
end

local function build_view(): { [string]: any }
    local view: { [string]: any } = {
        title = ui_label.pack(TITLE_KEY),
    }
    local ordered = sorted_records()
    if #ordered == 0 then
        view.empty = ui_label.pack(EMPTY_KEY)
        return view
    end
    local bodies = current_mind_bodies()
    local limit = if #ordered > MAX_DISPLAY_ROWS then MAX_DISPLAY_ROWS else #ordered
    for index = 1, limit do
        local entry = ordered[index]
        local key = string.format("row_%03d", index)
        local blood_name = blood_identity.name_of(entry.blood_type)
        local body = body_for_mind(bodies, entry.mind)
        local room = if body ~= nil then areas.name(body) else nil
        if blood_name ~= nil and room ~= nil then
            view[key] = {
                keyed = {
                    reference = { pack = ENTRY_IN_AREA_KEY },
                    args = {
                        { name = "name", value = { plain = entry.name } },
                        { name = "role", value = role_label_arg(entry.role) },
                        { name = "blood_type", value = { plain = blood_name } },
                        { name = "area", value = { plain = room } },
                    },
                },
            }
        elseif blood_name ~= nil then
            view[key] = {
                keyed = {
                    reference = { pack = ENTRY_KEY },
                    args = {
                        { name = "name", value = { plain = entry.name } },
                        { name = "role", value = role_label_arg(entry.role) },
                        { name = "blood_type", value = { plain = blood_name } },
                    },
                },
            }
        elseif room ~= nil then
            view[key] = {
                keyed = {
                    reference = { pack = ENTRY_UNTYPED_IN_AREA_KEY },
                    args = {
                        { name = "name", value = { plain = entry.name } },
                        { name = "role", value = role_label_arg(entry.role) },
                        { name = "area", value = { plain = room } },
                    },
                },
            }
        else
            view[key] = {
                keyed = {
                    reference = { pack = ENTRY_UNTYPED_KEY },
                    args = {
                        { name = "name", value = { plain = entry.name } },
                        { name = "role", value = role_label_arg(entry.role) },
                    },
                },
            }
        end
    end
    return view
end

function crew_record.reset(): ()
    table.clear(records)
    table.clear(records_by_identity)
    next_order = 0
    round_ended = false
end

function crew_record.on_round_end(): ()
    round_ended = true
end

function crew_record.record_role(mind: Mind?, role_id: string?): ()
    if round_ended or mind == nil then
        return
    end
    local entry = ensure_entry(mind, nil)
    entry.role = role_id
end

function crew_record.record_body(
    body: Handle,
    assigned: blood_identity.DonorIdentity?
): ()
    if round_ended then
        return
    end
    local mind = body.mind
    if mind == nil then
        return
    end
    local source = assigned or blood_identity.assigned_for(body)
    local current_identity = if blood_identity.is_current_for(source, mind) then source else nil
    local entry = ensure_entry(mind, current_identity)
    local blood_type = if source ~= nil then source.blood_type else blood_identity.type_of(body)
    local dna = if source ~= nil then source.dna else blood_identity.dna_of(body)
    if blood_type ~= nil then
        entry.blood_type = blood_type
    end
    if dna ~= nil then
        entry.dna = dna
    end
end

function crew_record.entries(): { CrewRecordSnapshot }
    local ordered = sorted_records()
    local bodies = current_mind_bodies()
    local out = table.create(#ordered) :: { CrewRecordSnapshot }
    for index, entry in ordered do
        local body = body_for_mind(bodies, entry.mind)
        local room = if body ~= nil then areas.name(body) else nil
        out[index] = {
            name = entry.name,
            role = entry.role,
            blood_type = entry.blood_type,
            blood_type_name = blood_identity.name_of(entry.blood_type),
            dna = entry.dna,
            area = room,
        }
    end
    return out
end

function crew_record.open(viewer: Handle, owner: Handle): ()
    ui.open({
        viewer = viewer,
        owner = owner,
        channel = crew_record.CHANNEL,
        view = build_view(),
        actions = {},
    })
end

function crew_record.on_self_use(ev: InteractionUsePayload): boolean
    crew_record.open(ev.actor, ev.subject)
    return true
end

return crew_record
