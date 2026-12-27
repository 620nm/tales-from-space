local host_illness = {}

local illnesses = require("@lib/medical/illnesses")
local contagion = require("@lib/medical/contagion")
local illness_course = require("@lib/medical/illness_course")

export type ExposureRoute = "fluid" | "airborne"

export type InfectionSnapshot = {
    id: string,
    index: number,
    stage: number,
    max_stages: number,
}

export type SocketMap = { [string]: SocketRead }

type InfectionRecord = illness_course.InfectionRecord
type IllnessDefinition = illnesses.IllnessDefinition
type ResistanceMap = { [string]: boolean }

local INFECTIONS_KEY = "lunatic/tfs:illnesses"
local RESISTANCE_KEY = "lunatic/tfs:illness_resistance"
local AIRBORNE_ELAPSED_SECONDS_KEY = "lunatic/tfs:biology.airborne_elapsed_seconds"
host_illness.AIRBORNE_ELAPSED_SECONDS_KEY = AIRBORNE_ELAPSED_SECONDS_KEY
local HOST_FIELDS = { INFECTIONS_KEY, RESISTANCE_KEY, AIRBORNE_ELAPSED_SECONDS_KEY }
local EMPTY_INDICES: { number } = {}
table.freeze(EMPTY_INDICES)

local function by_index(left: InfectionRecord, right: InfectionRecord): boolean
    return left.index < right.index
end

local function valid_number(value: any): boolean
    return typeof(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function read_infections(body: Handle): { InfectionRecord }
    return illness_course.copy_records(sim.field.get(body, INFECTIONS_KEY))
end

local function parse_resistance(raw: any): ResistanceMap
    local resistance: ResistanceMap = {}
    if typeof(raw) ~= "table" then
        return resistance
    end
    for _, id in raw do
        if typeof(id) == "string" then
            resistance[id] = true
        end
    end
    return resistance
end

local function copy_resistance(body: Handle): ResistanceMap
    return parse_resistance(sim.field.get(body, RESISTANCE_KEY))
end

local function write_infections(body: Handle, records: { InfectionRecord }): boolean
    return sim.field.set({ entity = body, key = INFECTIONS_KEY, value = records }) == nil
end

local function write_resistance(body: Handle, resistance: ResistanceMap): ()
    local list: { string } = {}
    for id, immune in resistance do
        if immune == true then
            list[#list + 1] = id
        end
    end
    table.sort(list)
    sim.field.set({ entity = body, key = RESISTANCE_KEY, value = list })
end

local function active_indices(records: { InfectionRecord }, state: any): { number }
    if #records == 0 or state == nil or not valid_number(state.fluid) or state.fluid <= 0 then
        return EMPTY_INDICES
    end
    local indices: { number } = {}
    for _, infection in records do
        indices[#indices + 1] = infection.index
    end
    return indices
end

local function synchronize_blood(body: Handle, records: { InfectionRecord }, state: any): ()
    contagion.replace_indices(body, active_indices(records, state))
end

local function sockets_for(body: Handle): SocketMap?
    return sim.sockets(body)
end

local function has_required_organs(sockets: SocketMap?, definition: IllnessDefinition): boolean
    if sockets == nil then
        return false
    end
    for _, id in definition.required_organs do
        local socket = sockets[id]
        if socket == nil or not socket.ok then
            return false
        end
    end
    return true
end

local function can_host(body: Handle, state: any): boolean
    return body.alive and state ~= nil and state.animate and state.plan == "human"
end

local function grant_resistance(resistance: ResistanceMap, illness_id: string): ResistanceMap
    local next_resistance: ResistanceMap = {}
    for id, immune in resistance do
        if immune then
            next_resistance[id] = true
        end
    end
    next_resistance[illness_id] = true
    return next_resistance
end

local function snapshot_records(records: { InfectionRecord }): { InfectionSnapshot }
    local rows: { InfectionSnapshot } = {}
    for _, infection in records do
        local definition = illnesses.get(infection.index)
        if definition ~= nil then
            rows[#rows + 1] = {
                id = definition.id,
                index = definition.index,
                stage = infection.stage,
                max_stages = definition.max_stages,
            }
        end
    end
    return rows
end

function host_illness.snapshot(body: Handle): { InfectionSnapshot }
    if not body.alive then
        return {}
    end
    return snapshot_records(read_infections(body))
end

-- A missing row means the life-pass write was refused or host processing was skipped.
function host_illness.snapshot_for_life(body: Handle, fields: { [string]: any }?): { InfectionSnapshot }
    local records = if fields ~= nil then fields[INFECTIONS_KEY] else nil
    if records ~= nil then
        return snapshot_records(records)
    end
    return host_illness.snapshot(body)
end

function host_illness.is_empty_life_batch(fields: { [string]: any }?): boolean
    local records = if fields ~= nil then fields[INFECTIONS_KEY] else nil
    return typeof(records) == "table" and #records == 0
end

function host_illness.resistant(body: Handle, id: string): boolean
    if not body.alive then
        return false
    end
    local resistance: any = sim.field.get(body, RESISTANCE_KEY)
    return typeof(resistance) == "table" and table.find(resistance, id) ~= nil
end

function host_illness.expose(body: Handle, indices: { number }, route: ExposureRoute): ()
    if not body.alive then
        return
    end

    local state = sim.body.read(body)
    if state == nil then
        contagion.replace_indices(body, {})
        return
    end

    local records = read_infections(body)
    if not can_host(body, state) then
        synchronize_blood(body, records, state)
        return
    end

    local sockets = sockets_for(body)
    local can_accept = sockets ~= nil
    if route == "fluid" then
        local heart = sockets and sockets.heart
        local fluid = state.fluid
        can_accept = can_accept
            and heart ~= nil
            and heart.ok
            and fluid ~= nil
            and valid_number(fluid)
            and fluid > 0
    elseif route ~= "airborne" then
        can_accept = false
    end

    if can_accept and next(indices) ~= nil then
        local resistance = copy_resistance(body)
        local active: { [number]: boolean } = {}
        local prior_count = #records
        for _, infection in records do
            active[infection.index] = true
        end

        for _, index in illness_course.canonical_indices(indices) do
            local definition = illnesses.get(index)
            if definition ~= nil
                and has_required_organs(sockets, definition)
                and not active[index]
                and resistance[definition.id] ~= true
            then
                records[#records + 1] = {
                    id = definition.id,
                    index = definition.index,
                    stage = 1,
                    half_stage = false,
                    stage_peaked = false,
                    peaked_cycles = 0,
                }
                active[index] = true
            end
        end
        if #records > prior_count then
            table.sort(records, by_index)
            write_infections(body, records)
        end
    end

    synchronize_blood(body, records, state)
end

function host_illness.attach(): ()
    sim.define("entity_field", INFECTIONS_KEY, {
        schema = {
            kind = "list",
            max_len = 32,
            item = {
                kind = "record",
                fields = {
                    id = { kind = "str", max_bytes = 64 },
                    index = "int",
                    stage = "int",
                    half_stage = "bool",
                    stage_peaked = "bool",
                    peaked_cycles = "float",
                },
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", RESISTANCE_KEY, {
        schema = {
            kind = "list",
            max_len = 64,
            item = { kind = "str", max_bytes = 64 },
        },
        replicate = "server",
    })
end

-- A supplied life-pass read stays valid through this synchronous callback.
function host_illness.on_life(
    ev: MobLifePayload,
    body_state: BodyRead?
): ({ [string]: any }?, BodyRead?, SocketMap?, boolean)
    local body = ev.entity
    if not body.alive then
        return nil, nil, nil, false
    end

    local state = if body_state ~= nil then body_state else sim.body.read(body)
    if not can_host(body, state) then
        return nil, nil, nil, false
    end

    local elapsed_seconds = ev.elapsed_seconds
    if not valid_number(elapsed_seconds) or elapsed_seconds <= 0 then
        return nil, nil, nil, false
    end

    local fields = sim.field.read(body, HOST_FIELDS)
    local records = illness_course.copy_records(fields[INFECTIONS_KEY])
    if #records == 0 then
        synchronize_blood(body, records, state)
        fields[INFECTIONS_KEY] = records
        return fields, state, nil, false
    end
    local resistance = parse_resistance(fields[RESISTANCE_KEY])
    local resistance_changed = false
    local sockets = sockets_for(body)
    local record_count = #records
    local next_record_count = 0

    for index = 1, record_count do
        local infection = records[index]
        local definition = illnesses.get(infection.index)
        if definition ~= nil and has_required_organs(sockets, definition) then
            local result = illness_course.tick(body, definition, infection, state, elapsed_seconds)
            if result.cured then
                if result.resistance then
                    resistance = grant_resistance(resistance, infection.id)
                    resistance_changed = true
                end
            else
                next_record_count += 1
                records[next_record_count] = infection
            end
        end
    end

    for index = record_count, next_record_count + 1, -1 do
        records[index] = nil
    end

    local infection_write_queued = write_infections(body, records)
    if resistance_changed then
        write_resistance(body, resistance)
    end
    synchronize_blood(body, records, state)
    fields[INFECTIONS_KEY] = if infection_write_queued then records else nil
    return fields, state, sockets, true
end

function host_illness.clear(body: Handle): ()
    if not body.alive then
        return
    end
    write_infections(body, {})
    synchronize_blood(body, {}, sim.body.read(body))
end

return host_illness
