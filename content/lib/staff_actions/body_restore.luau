-- Staff restore: replace missing default parts and organs, clear leaks,
-- capacity modifiers, posture holds, part flags, organ conditions and organ
-- damage, refill circulation blood, reset core temperature when present,
-- clear all damage pools, and restore living body facts once viable.
local blood_identity = require("@lib/blood_identity")
local breathing = require("@lib/breathing")
local host_illness = require("@lib/medical/host_illness")

local body_restore = {}

-- BODYTEMP_NORMAL (code/__DEFINES/atmospherics/atmos_mob_interaction.dm:53).
local BLOOD_TEMP_K = 310.15
local ALL_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "solid", "liquid", "gas", "suspended" }
table.freeze(ALL_PHASES)

type QueuedOrgan = {
    item_ref: EntityRef,
    seat: string,
}

type PendingRestore = {
    body_ref: EntityRef,
    admitted_part_spawns: { [number]: boolean },
    pending_part_spawns: number,
    pending_part_transfers: number,
    admitted_organ_spawns: { [number]: boolean },
    pending_organ_spawns: number,
    pending_organ_transfers: number,
    queued_organs: { QueuedOrgan },
    blood_type: number?,
    blood_dna: number?,
}

local next_restore_id = 0
local pending: { [number]: PendingRestore } = {}

local function sorted_keys<V>(map: { [string]: V }): { string }
    local keys: { string } = {}
    for key in map do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function despawn_if_alive(entity: Handle?): ()
    if entity ~= nil and entity.alive then
        sim.entity.despawn({ entity = entity })
    end
end

local function despawn_queued(queued: { QueuedOrgan }): ()
    for _, entry in queued do
        despawn_if_alive(sim.resolve(entry.item_ref))
    end
end

type MissingPart = { zone: string, proto: string }
type MissingOrgan = { id: string, proto: string }

type RestoreSnapshot = {
    body: BodyRead,
    parts: { [string]: PartRead }?,
    sockets: { [string]: SocketRead }?,
}

local function repair_seated(
    body: Handle,
    blood_type: number?,
    blood_dna: number?,
    snapshot: RestoreSnapshot?
): ()
    local parts = if snapshot ~= nil then snapshot.parts else sim.parts(body)
    if parts ~= nil then
        for _, zone in sorted_keys(parts) do
            local part = parts[zone]
            if part.present then
                local clear_flags: { string } = {}
                for flag, held in part.flags do
                    if held then
                        clear_flags[#clear_flags + 1] = flag
                    end
                end
                if #clear_flags > 0 then
                    table.sort(clear_flags)
                    sim.part.set_flags({ body = body, part = zone, clear = clear_flags })
                end
            end
        end
    end

    sim.leak.clear({ body = body })
    sim.capacity_mod.clear({ body = body })
    sim.posture.clear({ body = body })
    host_illness.clear(body)
    breathing.clear_waste_clock(body)

    local sockets = if snapshot ~= nil then snapshot.sockets else sim.sockets(body)
    if sockets ~= nil then
        for _, id in sorted_keys(sockets) do
            local sock = sockets[id]
            if sock.seated ~= false then
                for _, cond in sock.conditions do
                    sim.component.set_condition({
                        host = body,
                        selector = id,
                        condition = cond,
                        held = false,
                    })
                end
                sim.component.mend({ host = body, selector = id, amount = "all" })
            end
        end
    end

    local current = if snapshot ~= nil then snapshot.body else sim.body.read(body)
    if current ~= nil and current.properties.core_temperature_k ~= nil then
        sim.body.set_temperature({ body = body })
    end
    if current ~= nil and current.properties.deceased ~= nil then
        sim.body.set_property({ entity = body, property = "deceased", value = 0 })
    end

    sim.healing.apply({
        target = body,
        token = { kind = "restore_finish", blood_type = blood_type, blood_dna = blood_dna },
    })
end

local function maybe_seat_organs(rid: number): ()
    local job = pending[rid]
    if job == nil then
        return
    end
    if job.pending_part_spawns > 0 or job.pending_part_transfers > 0 or job.pending_organ_spawns > 0 then
        return
    end
    local body = sim.resolve(job.body_ref)
    if body == nil or not body.alive then
        despawn_queued(job.queued_organs)
        pending[rid] = nil
        return
    end
    if #job.queued_organs > 0 then
        local to_seat = job.queued_organs
        job.queued_organs = {}
        local transfers = 0
        for _, entry in to_seat do
            local item = sim.resolve(entry.item_ref)
            if item ~= nil and item.alive then
                sim.entity.transfer({
                    entity = item,
                    to = { holder = body, seat = entry.seat },
                    reason = "staff_restore",
                    token = { kind = "restore_organ_seat", rid = rid },
                })
                transfers += 1
            end
        end
        job.pending_organ_transfers = transfers
        if transfers > 0 then
            return
        end
    end
    if job.pending_organ_transfers > 0 then
        return
    end
    local blood_type = job.blood_type
    local blood_dna = job.blood_dna
    pending[rid] = nil
    repair_seated(body, blood_type, blood_dna)
end

local function on_spawn_done(ev: EntitySpawnDonePayload): ()
    local tok = ev.token
    if type(tok) ~= "table" then
        return
    end
    local kind = tok.kind
    local rid = tok.rid
    local seq = tok.seq
    if type(rid) ~= "number" or type(seq) ~= "number" then
        return
    end
    local job = pending[rid]
    if job == nil then
        if kind == "restore_part_spawn" or kind == "restore_organ_spawn" then
            despawn_if_alive(ev.entity)
        end
        return
    end
    if kind == "restore_part_spawn" then
        if not job.admitted_part_spawns[seq] then
            return
        end
        job.admitted_part_spawns[seq] = nil
        job.pending_part_spawns -= 1
        local body = sim.resolve(job.body_ref)
        if ev.result == "done" and ev.entity ~= nil and ev.entity.alive then
            if body ~= nil and body.alive and type(tok.seat) == "string" then
                sim.entity.transfer({
                    entity = ev.entity,
                    to = { holder = body, seat = tok.seat },
                    reason = "staff_restore",
                    token = { kind = "restore_part_seat", rid = rid },
                })
                job.pending_part_transfers += 1
            else
                despawn_if_alive(ev.entity)
            end
        end
        maybe_seat_organs(rid)
    elseif kind == "restore_organ_spawn" then
        if not job.admitted_organ_spawns[seq] then
            return
        end
        job.admitted_organ_spawns[seq] = nil
        job.pending_organ_spawns -= 1
        if ev.result == "done" and ev.entity ~= nil and ev.entity.alive then
            local body = sim.resolve(job.body_ref)
            if body ~= nil and body.alive and type(tok.seat) == "string" then
                job.queued_organs[#job.queued_organs + 1] = {
                    item_ref = ev.entity:ref(),
                    seat = tok.seat,
                }
            else
                despawn_if_alive(ev.entity)
            end
        end
        maybe_seat_organs(rid)
    end
end

local function on_transfer_done(ev: EntityTransferDonePayload): ()
    local tok = ev.token
    if type(tok) ~= "table" then
        return
    end
    local kind = tok.kind
    local rid = tok.rid
    if type(rid) ~= "number" then
        return
    end
    if (kind == "restore_part_seat" or kind == "restore_organ_seat") and ev.result ~= "done" then
        despawn_if_alive(ev.entity)
    end
    local job = pending[rid]
    if job == nil then
        return
    end
    if kind == "restore_part_seat" then
        job.pending_part_transfers -= 1
        maybe_seat_organs(rid)
    elseif kind == "restore_organ_seat" then
        job.pending_organ_transfers -= 1
        maybe_seat_organs(rid)
    end
end

local function on_healing_done(ev: HealingApplyDonePayload): ()
    local tok = ev.token
    if type(tok) ~= "table" or tok.kind ~= "restore_finish" then
        return
    end
    local body = ev.target
    if body == nil or not body.alive then
        return
    end
    local snap = sim.body.read(body)
    if snap == nil then
        return
    end
    local blood_type = if type(tok.blood_type) == "number" then tok.blood_type else nil
    local blood_dna = if type(tok.blood_dna) == "number" then tok.blood_dna else nil
    if snap.fluid ~= nil and snap.fluid > 0 then
        if blood_type ~= nil and blood_dna ~= nil then
            blood_identity.stamp_vessel(body, blood_type, blood_dna)
        else
            blood_identity.stamp(body)
        end
    end
    if snap.viable then
        sim.body.set_facts({
            entity = body,
            facts = {
                lens = false,
                animate = true,
                controllable = true,
                hearing = true,
                speech = true,
                grasping = true,
                label = "",
            },
        })
    end
end

local function restore(ev: StaffActionPayload): boolean | { refused: string }
    local body = ev.target
    if body == nil or not body.alive then
        return { refused = "lunatic/tfs:staff.not_a_body" }
    end
    local snap = sim.body.read(body)
    if snap == nil or snap.plan == "observer" or snap.plan == "room_observer" then
        return { refused = "lunatic/tfs:staff.not_a_body" }
    end

    local blood_type = blood_identity.type_of(body)
    local blood_dna = blood_identity.dna_of(body)

    -- Refill circulation while inside the staff.action frame (`staff_reach`).
    -- If the circulation part is missing, spawning its default item below mints
    -- a full blood supply through the item's own circulation specification.
    if snap.fluid ~= nil and snap.fluid_normal ~= nil and snap.fluid_normal > 0 then
        sim.matter.extract({
            owner = body,
            amount = "all",
            phases = ALL_PHASES,
        })
        sim.matter.deposit({
            owner = body,
            substance = "blood",
            moles = snap.fluid_normal,
            temp_k = BLOOD_TEMP_K,
        })
    end

    local missing_parts: { MissingPart } = {}
    local parts = sim.parts(body)
    if parts ~= nil then
        for zone, part in parts do
            if not part.present and part.default ~= nil then
                missing_parts[#missing_parts + 1] = { zone = zone, proto = part.default }
            end
        end
    end

    local missing_organs: { MissingOrgan } = {}
    local sockets = sim.sockets(body)
    if sockets ~= nil then
        for id, sock in sockets do
            if sock.seated == false and sock.default ~= nil then
                missing_organs[#missing_organs + 1] = { id = id, proto = sock.default }
            end
        end
    end

    local site = body.site or body.tile
    if (#missing_parts > 0 or #missing_organs > 0) and site ~= nil then
        -- Only missing defaults need spawn order.
        if #missing_parts > 1 then
            table.sort(missing_parts, function(a: MissingPart, b: MissingPart): boolean
                return a.zone < b.zone
            end)
        end
        if #missing_organs > 1 then
            table.sort(missing_organs, function(a: MissingOrgan, b: MissingOrgan): boolean
                return a.id < b.id
            end)
        end
        next_restore_id += 1
        local rid = next_restore_id
        local admitted_part_spawns: { [number]: boolean } = {}
        local part_spawns = 0
        for seq, part in missing_parts do
            local err = sim.entity.spawn({
                definition = part.proto,
                at = site,
                token = { kind = "restore_part_spawn", rid = rid, seat = part.zone, seq = seq },
            })
            if err == nil then
                admitted_part_spawns[seq] = true
                part_spawns += 1
            end
        end
        local admitted_organ_spawns: { [number]: boolean } = {}
        local organ_spawns = 0
        for seq, organ in missing_organs do
            local err = sim.entity.spawn({
                definition = organ.proto,
                at = site,
                token = { kind = "restore_organ_spawn", rid = rid, seat = organ.id, seq = seq },
            })
            if err == nil then
                admitted_organ_spawns[seq] = true
                organ_spawns += 1
            end
        end
        if part_spawns > 0 or organ_spawns > 0 then
            pending[rid] = {
                body_ref = body:ref(),
                admitted_part_spawns = admitted_part_spawns,
                pending_part_spawns = part_spawns,
                pending_part_transfers = 0,
                admitted_organ_spawns = admitted_organ_spawns,
                pending_organ_spawns = organ_spawns,
                pending_organ_transfers = 0,
                queued_organs = {},
                blood_type = blood_type,
                blood_dna = blood_dna,
            }
            return true
        end
    end

    -- No admitted replacement work. The same occurrence still owns both reads.
    repair_seated(body, blood_type, blood_dna, { body = snap, parts = parts, sockets = sockets })
    return true
end

function body_restore.register(): ()
    sim.handle("round.bootstrap", { kind = "react" }, function()
        next_restore_id = 0
        pending = {}
    end)
    local action = sim.define("staff_action", "lunatic/tfs:body_restore", {
        requires = "tfs_staff.restore",
        label_key = "lunatic/tfs:staff.restore",
        description_key = "lunatic/tfs:staff.restore_help",
        group = "body",
        confirm = false,
        target = "entity",
    })
    action:handle("staff.action", { kind = "replace" }, restore)
    action:handle("entity.spawn.done", { kind = "react", issued_by_me = true }, on_spawn_done)
    action:handle("entity.transfer.done", { kind = "react", issued_by_me = true }, on_transfer_done)
    action:handle("healing.apply.done", { kind = "react", issued_by_me = true }, on_healing_done)
end

return body_restore
