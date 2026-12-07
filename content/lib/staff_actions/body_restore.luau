-- Staff restore: replace missing default parts and organs, clear leaks,
-- capacity modifiers, posture holds, part flags, organ conditions and organ
-- damage, refill circulation blood, clear all damage pools, and restore
-- living body facts once viable.
local blood_identity = require("@lib/blood_identity")

local body_restore = {}

-- BODYTEMP_NORMAL (code/__DEFINES/atmospherics/atmos_mob_interaction.dm:53).
local BLOOD_TEMP_K = 310.15
local ALL_PHASES: { "gas" | "liquid" | "solid" } = { "solid", "liquid", "gas" }

type QueuedOrgan = {
    item_ref: EntityRef,
    seat: string,
}

type PendingRestore = {
    body_ref: EntityRef,
    pending_part_spawns: number,
    pending_part_transfers: number,
    pending_organ_spawns: number,
    pending_organ_transfers: number,
    queued_organs: { QueuedOrgan },
    blood_type: number?,
}

type PendingFinish = {
    body_ref: EntityRef,
    blood_type: number?,
}

local next_restore_id = 0
local pending: { [number]: PendingRestore } = {}
local finish_pending: { [number]: PendingFinish } = {}

local function sorted_keys<V>(map: { [string]: V }): { string }
    local keys: { string } = {}
    for key in pairs(map) do
        table.insert(keys, key)
    end
    table.sort(keys)
    return keys
end

local function repair_seated(body: Handle, blood_type: number?): ()
    local parts = sim.parts(body)
    if parts ~= nil then
        for _, zone in ipairs(sorted_keys(parts)) do
            local part = parts[zone]
            if part.present then
                local clear_flags: { string } = {}
                for flag, held in pairs(part.flags) do
                    if held then
                        table.insert(clear_flags, flag)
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

    local sockets = sim.sockets(body)
    if sockets ~= nil then
        for _, id in ipairs(sorted_keys(sockets)) do
            local sock = sockets[id]
            if sock.seated ~= false then
                for _, cond in ipairs(sock.conditions) do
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

    next_restore_id += 1
    local fid = next_restore_id
    finish_pending[fid] = {
        body_ref = body:ref(),
        blood_type = blood_type,
    }
    sim.healing.apply({
        target = body,
        token = { kind = "restore_finish", fid = fid },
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
        pending[rid] = nil
        return
    end
    if #job.queued_organs > 0 then
        local to_seat = job.queued_organs
        job.queued_organs = {}
        local transfers = 0
        for _, entry in ipairs(to_seat) do
            local item = sim.resolve(entry.item_ref)
            if item ~= nil and item.alive then
                transfers += 1
                sim.entity.transfer({
                    entity = item,
                    to = { holder = body, seat = entry.seat },
                    reason = "staff_restore",
                    token = { kind = "restore_organ_seat", rid = rid },
                })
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
    pending[rid] = nil
    repair_seated(body, blood_type)
end

local function on_spawn_done(ev: EntitySpawnDonePayload): ()
    local tok = ev.token
    if type(tok) ~= "table" then
        return
    end
    local kind = tok.kind
    local rid = tok.rid
    if type(rid) ~= "number" then
        return
    end
    local job = pending[rid]
    if job == nil then
        return
    end
    if kind == "restore_part_spawn" then
        job.pending_part_spawns -= 1
        local body = sim.resolve(job.body_ref)
        if ev.result == "done" and ev.entity ~= nil and ev.entity.alive and body ~= nil and body.alive and type(tok.seat) == "string" then
            job.pending_part_transfers += 1
            sim.entity.transfer({
                entity = ev.entity,
                to = { holder = body, seat = tok.seat },
                reason = "staff_restore",
                token = { kind = "restore_part_seat", rid = rid },
            })
        end
        maybe_seat_organs(rid)
    elseif kind == "restore_organ_spawn" then
        job.pending_organ_spawns -= 1
        if ev.result == "done" and ev.entity ~= nil and ev.entity.alive and type(tok.seat) == "string" then
            table.insert(job.queued_organs, { item_ref = ev.entity:ref(), seat = tok.seat })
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
    if type(tok) ~= "table" or tok.kind ~= "restore_finish" or type(tok.fid) ~= "number" then
        return
    end
    local entry = finish_pending[tok.fid]
    finish_pending[tok.fid] = nil
    if entry == nil then
        return
    end
    local body = sim.resolve(entry.body_ref)
    if body == nil or not body.alive then
        return
    end
    local snap = sim.body.read(body)
    if snap == nil then
        return
    end
    if snap.fluid ~= nil and snap.fluid > 0 then
        if entry.blood_type ~= nil then
            blood_identity.stamp_vessel(body, entry.blood_type)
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
    if snap == nil then
        return { refused = "lunatic/tfs:staff.not_a_body" }
    end

    local blood_type = blood_identity.type_of(body)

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

    local missing_parts: { { zone: string, proto: string } } = {}
    local parts = sim.parts(body)
    if parts ~= nil then
        for _, zone in ipairs(sorted_keys(parts)) do
            local part = parts[zone]
            if not part.present and part.default ~= nil then
                table.insert(missing_parts, { zone = zone, proto = part.default })
            end
        end
    end

    local missing_organs: { { id: string, proto: string } } = {}
    local sockets = sim.sockets(body)
    if sockets ~= nil then
        for _, id in ipairs(sorted_keys(sockets)) do
            local sock = sockets[id]
            if sock.seated == false and sock.default ~= nil then
                table.insert(missing_organs, { id = id, proto = sock.default })
            end
        end
    end

    local site = body.site or body.tile
    if (#missing_parts > 0 or #missing_organs > 0) and site ~= nil then
        next_restore_id += 1
        local rid = next_restore_id
        pending[rid] = {
            body_ref = body:ref(),
            pending_part_spawns = #missing_parts,
            pending_part_transfers = 0,
            pending_organ_spawns = #missing_organs,
            pending_organ_transfers = 0,
            queued_organs = {},
            blood_type = blood_type,
        }
        for _, part in ipairs(missing_parts) do
            sim.entity.spawn({
                definition = part.proto,
                at = site,
                token = { kind = "restore_part_spawn", rid = rid, seat = part.zone },
            })
        end
        for _, organ in ipairs(missing_organs) do
            sim.entity.spawn({
                definition = organ.proto,
                at = site,
                token = { kind = "restore_organ_spawn", rid = rid, seat = organ.id },
            })
        end
        return true
    end

    repair_seated(body, blood_type)
    return true
end

function body_restore.register(): ()
    sim.handle("round.bootstrap", { kind = "react" }, function()
        next_restore_id = 0
        pending = {}
        finish_pending = {}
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
