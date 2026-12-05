-- Salvage waits for one exact native despawn receipt before creating items.
-- Callers validate their own action guards and treat a true request as queued.
-- Every despawn producer for an attached prototype family uses this helper.

export type DeconstructionSpec = {
    definition: string,
    count: number,
    units: number?,
}

-- on_completed follows authorized salvage; before_despawn is a fixture seam.
export type Request = (
    target: Handle,
    on_completed: (() -> ())?,
    before_despawn: ((Handle, TileAddress) -> ())?
) -> boolean

type Ticket = {
    serial: number,
    target: Handle,
    root_proto: string,
    prototype: string,
    at: TileAddress,
    definition: string,
    count: number,
    units: number?,
    on_completed: (() -> ())?,
}

local TICKET_DEFINITION = "lunatic/tfs:deconstruction_ticket"

local ticket: Ticket? = nil
local request_serial = 0
local processing_receipt = false
local ticket_field_declared = false
local receipt_handler_installed = false

local function in_prototype_family(prototype: string, root_proto: string): boolean
    return prototype == root_proto
        or string.sub(prototype, 1, #root_proto + 1) == root_proto .. "."
end

local function on_despawn_done(ev: EntityDespawnDonePayload): ()
    if processing_receipt then
        return
    end

    local active_ticket = ticket
    if active_ticket == nil then
        return
    end

    if ev.token ~= active_ticket.serial then
        if active_ticket.target.alive
            and sim.field.get(active_ticket.target, TICKET_DEFINITION) ~= active_ticket.serial
        then
            -- A staged error can leave Lua scratch behind after its effects roll back.
            -- Only the committed serial on the target can authorize this receipt.
            ticket = nil
        end
        return
    end

    ticket = nil
    if active_ticket.target.alive then
        sim.field.clear({ entity = active_ticket.target, key = TICKET_DEFINITION })
    end

    local at = ev.at
    if not in_prototype_family(active_ticket.prototype, active_ticket.root_proto)
        or ev.identity ~= active_ticket.prototype
        or at == nil
        or at ~= active_ticket.at
    then
        return
    end

    local salvage_authorized = ev.result == "done"
        and ev.reason == nil
        and not active_ticket.target.alive
    if not salvage_authorized then
        return
    end

    processing_receipt = true
    local units = active_ticket.units
    if units == nil then
        for _ = 1, active_ticket.count do
            sim.entity.spawn({ definition = active_ticket.definition, at = at })
        end
    else
        for _ = 1, active_ticket.count do
            sim.entity.spawn({
                definition = active_ticket.definition,
                at = at,
                initial = { units = units },
            })
        end
    end
    if active_ticket.on_completed ~= nil then
        active_ticket.on_completed()
    end
    processing_receipt = false
end

local function ensure_runtime_bindings(): ()
    if not ticket_field_declared then
        sim.define("entity_field", TICKET_DEFINITION, {
            schema = "int",
            replicate = "server",
        })
        ticket_field_declared = true
    end

    if not receipt_handler_installed then
        sim.handle("entity.despawn.done", { kind = "react" }, on_despawn_done)
        sim.handle("round.bootstrap", { kind = "react" }, function()
            ticket = nil
            processing_receipt = false
        end)
        receipt_handler_installed = true
    end
end

local function attach(
    _behavior: Definition,
    root_proto: string,
    spec: DeconstructionSpec
): Request
    assert(root_proto ~= "", "deconstruction root prototype is required")
    assert(spec.definition ~= "", "deconstruction salvage definition is required")
    assert(
        spec.count > 0 and spec.count % 1 == 0,
        "deconstruction count must be a positive integer"
    )
    local units = spec.units
    assert(
        units == nil
            or (
                units >= 1
                and units <= 4294967295
                and units % 1 == 0
            ),
        "deconstruction units must be a positive finite integer in the u32 range"
    )

    ensure_runtime_bindings()

    local definition = spec.definition
    local count = spec.count

    local function request(
        target: Handle,
        on_completed: (() -> ())?,
        before_despawn: ((Handle, TileAddress) -> ())?
    ): boolean
        if processing_receipt then
            return false
        end

        local active_ticket = ticket
        if active_ticket ~= nil then
            if active_ticket.target.alive
                and sim.field.get(active_ticket.target, TICKET_DEFINITION) == active_ticket.serial
            then
                return false
            end
            ticket = nil
        end

        if not target.alive then
            return false
        end

        local prototype = target.prototype
        if prototype == nil or not in_prototype_family(prototype, root_proto) then
            return false
        end

        local at = target.tile
        if at == nil then
            return false
        end
        request_serial += 1
        local serial = request_serial
        ticket = {
            serial = serial,
            target = target,
            root_proto = root_proto,
            prototype = prototype,
            at = at,
            definition = definition,
            count = count,
            units = units,
            on_completed = on_completed,
        }

        sim.field.set({ entity = target, key = TICKET_DEFINITION, value = serial })
        if before_despawn ~= nil then
            before_despawn(target, at)
        end
        sim.entity.despawn({ entity = target, contents = "release", token = serial })
        return true
    end

    return request
end

return {
    attach = attach,
}
