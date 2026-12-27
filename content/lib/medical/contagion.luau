local contagion = {}

local illnesses = require("@lib/medical/illnesses")
local disinfection = require("@lib/medical/disinfection")

contagion.KIND = "contagion"

export type FluidExposure = (body: Handle, indices: { number }) -> ()

local function canonical_indices(indices: { number }): { number }
    local seen: { [number]: boolean } = {}
    local canonical: { number } = {}
    for _, index in indices do
        if typeof(index) ~= "number"
            or index ~= index
            or index < 0
            or index % 1 ~= 0
            or illnesses.get(index) == nil
        then
            error("invalid contagion illness index")
        end
        if not seen[index] then
            seen[index] = true
            canonical[#canonical + 1] = index
        end
    end
    table.sort(canonical)
    return canonical
end

local function rider_rows(owner: Handle): { RiderEntry }?
    if not owner.alive then
        return nil
    end
    return sim.riders(owner)
end

local function row_indices(row: RiderEntry): { number }
    local raw = row.fields.illnesses
    if typeof(raw) ~= "table" then
        error("contagion rider has no illness reference set")
    end
    return canonical_indices(raw :: { number })
end

local function same_indices(left: { number }, right: { number }): boolean
    if #left ~= #right then
        return false
    end
    for index, value in left do
        if value ~= right[index] then
            return false
        end
    end
    return true
end

local function settled_matches(rows: { RiderEntry }?, desired: { number }): boolean
    if rows == nil then
        return false
    end
    local count = 0
    for _, row in rows do
        if row.id == contagion.KIND then
            count += 1
            if count ~= 1 or row.pending == true then
                return false
            end
            if not same_indices(row_indices(row), desired) then
                return false
            end
        end
    end
    return count == 1
end

local function has_rider(rows: { RiderEntry }?): boolean
    if rows == nil then
        return false
    end
    for _, row in rows do
        if row.id == contagion.KIND then
            return true
        end
    end
    return false
end

local function read_indices(owner: Handle): { number }
    local found: { [number]: boolean } = {}
    local rows = rider_rows(owner)
    if rows ~= nil then
        for _, row in rows do
            if row.id == contagion.KIND then
                for _, index in row_indices(row) do
                    found[index] = true
                end
            end
        end
    end
    local result: { number } = {}
    for index in found do
        result[#result + 1] = index
    end
    table.sort(result)
    return result
end
contagion.indices = read_indices

local function replace_indices(owner: Handle, indices: { number }): ()
    local desired = if next(indices) == nil then indices else canonical_indices(indices)
    if not owner.alive then
        return
    end

    local rows = sim.riders(owner)
    if #desired == 0 then
        if has_rider(rows) then
            sim.rider.clear({ owner = owner, rider = contagion.KIND })
        end
        return
    end

    if rows == nil then
        error("cannot write contagion without owner matter")
    end
    if settled_matches(rows, desired) then
        return
    end
    sim.rider.set({ owner = owner, rider = contagion.KIND, fields = { illnesses = desired } })
end
contagion.replace_indices = replace_indices

function contagion.seed_vessel(vessel: Handle, ids: { string }): ()
    local requested: { number } = {}
    for _, id in ids do
        if typeof(id) ~= "string" then
            error("invalid contagion illness id")
        end
        local index = illnesses.index_of(id)
        if index == nil then
            error("unknown contagion illness id")
        end
        requested[#requested + 1] = index
    end

    local combined = read_indices(vessel)
    for _, index in requested do
        combined[#combined + 1] = index
    end
    local desired = canonical_indices(combined)
    if not vessel.alive then
        return
    end
    replace_indices(vessel, desired)
    disinfection.arrived(vessel, desired)
end

local function on_arrived(expose_fluid: FluidExposure, ev: MatterRiderArrivedPayload): ()
    if ev.rider ~= contagion.KIND or ev.result ~= "done" then
        return
    end
    local indices = read_indices(ev.holder)
    if ev.body ~= nil then
        expose_fluid(ev.body, indices)
    else
        disinfection.arrived(ev.holder, indices)
    end
end

local function on_meet(expose_fluid: FluidExposure, ev: MatterRiderMeetPayload): ()
    if ev.rider ~= contagion.KIND or ev.result ~= "done" then
        return
    end
    local indices = read_indices(ev.holder)
    if ev.body ~= nil then
        -- Exposure owns host acceptance and synchronizes the bloodstream rider.
        expose_fluid(ev.body, indices)
        return
    end

    replace_indices(ev.holder, indices)
    disinfection.arrived(ev.holder, indices)
end

local function on_cleared(ev: MatterRiderClearedPayload): ()
    if ev.rider == contagion.KIND and ev.result == "done" and ev.body == nil then
        disinfection.cleared(ev.holder)
    end
end

function contagion.attach(expose_fluid: FluidExposure): ()
    local definition = sim.define("behavior", "lunatic/tfs:" .. contagion.KIND, {
        prototype = contagion.KIND,
    })
    definition:handle("matter.rider.arrived", { kind = "react" }, function(ev: MatterRiderArrivedPayload): ()
        on_arrived(expose_fluid, ev)
    end)
    definition:handle("matter.rider.meet", { kind = "react" }, function(ev: MatterRiderMeetPayload): ()
        on_meet(expose_fluid, ev)
    end)
    definition:handle("matter.rider.cleared", { kind = "react" }, on_cleared)
end

return contagion
