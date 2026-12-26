-- Combined operation catalog, part/socket admission, candidate collection,
-- refusal diagnosis, and operating computer projection.
local preserved_organ = require("@lib/medical/preserved_organ")
local organic = require("@lib/medical/surgery_organic")
local mechanic = require("@lib/medical/surgery_mechanic")
local tools = require("@lib/medical/surgery_tools")
local types = require("@lib/medical/surgery_types")

local catalog = {}

local merged: { types.Operation } = {}
for _, op in organic do
    merged[#merged + 1] = op
end
for _, op in mechanic do
    merged[#merged + 1] = op
end
local OPERATIONS: { types.Operation } = merged
table.freeze(OPERATIONS)

local function list_has(list: { string }?, needle: string): boolean
    if list == nil then
        return false
    end
    for _, entry in list do
        if entry == needle then
            return true
        end
    end
    return false
end

local function sorted_keys<V>(map: { [string]: V }): { string }
    local keys: { string } = {}
    for key in map do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

function catalog.operations(): { types.Operation }
    return OPERATIONS
end

function catalog.list_has(list: { string }?, needle: string): boolean
    return list_has(list, needle)
end

function catalog.part_has_seated_organs(part: PartRead): boolean
    for _, seated in part.organs do
        if seated ~= false then
            return true
        end
    end
    return false
end

function catalog.socket_flags_ok(sock: SocketRead, flags: { [string]: boolean }): boolean
    for _, flag in sock.requires do
        if flags[flag] ~= true then
            return false
        end
    end
    return true
end

function catalog.part_matches(op: types.Operation, part: PartRead, zone: string): boolean
    if op.limb == "attach" then
        return not part.present
    end
    if not part.present then
        return false
    end
    if op.target_zone ~= nil and zone ~= op.target_zone then
        return false
    end
    if op.non_chest and zone == "chest" then
        return false
    end
    local flags = part.flags
    if op.requires_head_bone_sawed and zone == "head" and flags.bone_sawed ~= true then
        return false
    end
    if op.part_any ~= nil then
        local found = false
        for _, tag in op.part_any do
            if list_has(part.tags, tag) then
                found = true
                break
            end
        end
        if not found then
            return false
        end
    end
    if op.part_none ~= nil then
        for _, tag in op.part_none do
            if list_has(part.tags, tag) then
                return false
            end
        end
    end
    if op.requires ~= nil then
        for _, flag in op.requires do
            if flags[flag] ~= true then
                return false
            end
        end
    end
    if op.any ~= nil then
        local found = false
        for _, flag in op.any do
            if flags[flag] == true then
                found = true
                break
            end
        end
        if not found then
            return false
        end
    end
    if op.blocked ~= nil then
        for _, flag in op.blocked do
            if flags[flag] == true then
                return false
            end
        end
    end
    return true
end

function catalog.repair_eligible(op: types.Operation, sock: SocketRead): boolean
    if sock.seated == false or sock.damage == nil or sock.max == nil then
        return false
    end
    if op.organ_tag ~= nil and not list_has(sock.tags, op.organ_tag) then
        return false
    end
    if op.organ_any ~= nil or op.organ_none ~= nil then
        local organ = sim.organ(sock.seated)
        if organ == nil then
            return false
        end
        if op.organ_any ~= nil then
            local found = false
            for _, tag in op.organ_any do
                if list_has(organ.tags, tag) then
                    found = true
                    break
                end
            end
            if not found then
                return false
            end
        end
        if op.organ_none ~= nil then
            for _, tag in op.organ_none do
                if list_has(organ.tags, tag) then
                    return false
                end
            end
        end
    end
    if op.organ_repeatable then
        return sock.damage > 0
    end
    if sock.damage <= 0 then
        return false
    end
    local threshold = sock.max * (op.organ_heal_to or 0)
    if sock.damage <= threshold then
        return false
    end
    return not list_has(sock.conditions, preserved_organ.operated_on)
end

function catalog.revival_eligible(op: types.Operation, sockets: { [string]: SocketRead }?): boolean
    local brain_sock = if sockets ~= nil then sockets.brain else nil
    if brain_sock == nil or brain_sock.seated == false then
        return false
    end
    local brain = sim.organ(brain_sock.seated)
    if brain == nil then
        return false
    end
    local want_robotic = op.revival == "mechanic"
    return list_has(brain.tags, "robotic") == want_robotic
end

local function socket_matches(
    op: types.Operation,
    id: string,
    socket: SocketRead,
    held_organ: OrganRead?
): boolean
    if op.organ == "insert" then
        return socket.seated == false and held_organ ~= nil and held_organ.slot == id
    end
    if socket.seated == false then
        return false
    end
    return op.organ == "remove" or (op.organ == "repair" and catalog.repair_eligible(op, socket))
end

function catalog.collect_candidates(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    implement: Handle?,
    diagnose: boolean
): ({ types.Candidate }, boolean, string?)
    local body = sim.body.read(patient)
    if body == nil then
        return {}, false, nil
    end
    local parts = sim.parts(patient)
    local part = if parts ~= nil then parts[zone] else nil
    if part == nil then
        return {}, false, nil
    end
    local is_self = surgeon == patient
    local lying = body.posture == "lying"
    local covered = tools.is_covered(patient, zone)
    local sockets = sim.sockets(patient)
    local socket_ids: { string } = if sockets ~= nil then sorted_keys(sockets) else {}
    local held_organ = if implement ~= nil then sim.organ(implement) else nil
    local impl_ctx = tools.make_implement_context(implement, true, held_organ ~= nil)
    local implement_name: string? = nil
    local blocked_by_organs = false

    local out: { types.Candidate } = {}
    local passes = if diagnose and (not lying or covered) then 4 else 1
    for pass = 1, passes do
        local needs_lying = pass == 2 or pass == 4
        local needs_uncover = pass >= 3
        if (needs_lying and lying) or (needs_uncover and not covered) then
            continue
        end
        local message = if pass == 1 then nil
            elseif needs_lying then "lunatic/tfs:lib.surgery.not_lying_down"
            else "lunatic/tfs:lib.surgery.site_covered"
        for _, op in OPERATIONS do
            if op.self_only and not is_self then
                continue
            end
            if is_self and not op.self_only and not op.self_operable then
                continue
            end
            if op.dead_only and body.animate then
                continue
            end
            if (not lying and op.lying ~= false) ~= needs_lying then
                continue
            end
            if (covered and not op.ignore_clothes) ~= needs_uncover then
                continue
            end
            local mult = tools.implement_mult_ctx(op, impl_ctx)
            if mult == nil or not catalog.part_matches(op, part, zone) then
                continue
            end
            if op.tend ~= nil and (body.pools[op.tend] or 0) <= 0 then
                continue
            end
            if op.limb == "attach" then
                local spec = tools.limb_spec(impl_ctx.proto)
                if spec == nil or spec.zone ~= zone then
                    continue
                end
            elseif op.limb == "amputate" then
                if catalog.part_has_seated_organs(part) then
                    if pass == 1 then
                        blocked_by_organs = true
                    end
                    continue
                end
            elseif op.revival ~= nil and not catalog.revival_eligible(op, sockets) then
                continue
            end

            if op.organ == nil then
                if message ~= nil then
                    return out, blocked_by_organs, message
                end
                out[#out + 1] = {
                    id = op.id,
                    op = op,
                    tool_mult = mult,
                    socket = nil,
                    organ_name = nil,
                }
            elseif sockets ~= nil then
                for _, socket_id in socket_ids do
                    local sock = sockets[socket_id]
                    if
                        sock.zone ~= zone
                        or not catalog.socket_flags_ok(sock, part.flags)
                        or not socket_matches(op, socket_id, sock, held_organ)
                    then
                        continue
                    end
                    if message ~= nil then
                        return out, blocked_by_organs, message
                    end
                    local organ_name = sock.name or socket_id
                    if op.organ == "insert" and implement ~= nil then
                        if implement_name == nil then
                            implement_name = implement.name or socket_id
                        end
                        organ_name = implement_name
                    end
                    out[#out + 1] = {
                        id = op.id .. "|" .. socket_id,
                        op = op,
                        tool_mult = mult,
                        socket = socket_id,
                        organ_name = organ_name,
                    }
                end
            end
        end
        if #out > 0 then
            break
        end
    end
    return out, blocked_by_organs, nil
end

function catalog.console_ops(): { types.ConsoleOp }
    local out: { types.ConsoleOp } = {}
    for _, op in OPERATIONS do
        out[#out + 1] = {
            id = op.id,
            recommended_tool = op.recommended_tool,
            part_any = op.part_any,
            part_none = op.part_none,
            target_zone = op.target_zone,
            non_chest = op.non_chest,
            requires_head_bone_sawed = op.requires_head_bone_sawed,
            missing_part = if op.limb == "attach" then true else nil,
            needs_damage = op.tend,
            requires = op.requires,
            any = op.any,
            blocked = op.blocked,
            ignore_clothes = op.ignore_clothes == true,
            self_only = op.self_only == true,
            dead_only = op.dead_only == true,
            organ = op.organ,
            organ_tag = op.organ_tag,
            organ_any = op.organ_any,
            organ_none = op.organ_none,
            limb = op.limb,
            revival = op.revival,
        }
    end
    return out
end

function catalog.zones_for(parts: { [string]: PartRead }?): { { id: string, label: string } }
    if parts == nil then
        return {}
    end
    local seen: { [string]: boolean } = {}
    local out: { { id: string, label: string } } = {}
    for _, id in types.DEFAULT_ZONE_ORDER do
        local row = parts[id]
        if row ~= nil then
            seen[id] = true
            out[#out + 1] = { id = id, label = row.label }
        end
    end
    for _, id in sorted_keys(parts) do
        if not seen[id] then
            local row = parts[id]
            out[#out + 1] = { id = id, label = row.label }
        end
    end
    return out
end

return catalog
