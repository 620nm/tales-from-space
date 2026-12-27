-- Organ conditions shared by organic organs: `preserved` freezes heal/decay
-- in cold storage, and `operated_on` marks a one-shot surgical repair.
-- Also owns the round-local refcounted `preserved` lease shared by freezers
-- and cadaver chambers so releasing one container never clobbers another.
local preserved_organ = {}

preserved_organ.condition = "preserved"
preserved_organ.operated_on = "operated_on"
local preserved = { id = preserved_organ.condition, heals = false }
table.freeze(preserved)
local operated = { id = preserved_organ.operated_on }
table.freeze(operated)
local conditions = { preserved, operated }
table.freeze(conditions)
preserved_organ.conditions = conditions

function preserved_organ.same_ordered_handles(left: { Handle }, right: { Handle }): boolean
    if #left ~= #right then
        return false
    end
    for index, organ in left do
        if organ ~= right[index] then
            return false
        end
    end
    return true
end

type OrganLease = {
    organ: Handle,
    holders: { [string]: boolean },
    count: number,
}

local leases: { [string]: OrganLease } = {}

function preserved_organ.can_preserve_tags(tags: { string }): boolean
    for _, tag in tags do
        if tag == "robotic" then
            return false
        end
    end
    return true
end

function preserved_organ.can_preserve(organ: OrganRead): boolean
    return preserved_organ.can_preserve_tags(organ.tags)
end

local function apply_preserved(organ: Handle, held: boolean): ()
    if organ.alive ~= true then
        return
    end
    local cur = sim.organ(organ)
    if cur == nil or not preserved_organ.can_preserve_tags(cur.tags) then
        return
    end
    local host = if cur.body ~= nil then cur.body else organ
    sim.component.set_condition({
        host = host,
        selector = cur.slot,
        condition = preserved_organ.condition,
        held = held,
    })
end

function preserved_organ.acquire(owner_key: string, organ: Handle): boolean
    local key = tostring(organ)
    local lease = leases[key]
    if lease == nil then
        lease = { organ = organ, holders = {}, count = 0 }
        leases[key] = lease
    end
    if lease.holders[owner_key] then
        return false
    end
    lease.holders[owner_key] = true
    lease.count += 1
    if lease.count == 1 then
        apply_preserved(organ, true)
    end
    return true
end

function preserved_organ.release(owner_key: string, organ: Handle): ()
    local key = tostring(organ)
    local lease = leases[key]
    if lease == nil or not lease.holders[owner_key] then
        return
    end
    lease.holders[owner_key] = nil
    lease.count -= 1
    if lease.count <= 0 then
        leases[key] = nil
        apply_preserved(organ, false)
    end
end

local function contains(list: { Handle }, wanted: Handle): boolean
    for _, entry in list do
        if entry == wanted then
            return true
        end
    end
    return false
end

-- Make `held`, the organs `owner_key` has a lease on, match `wanted`.
function preserved_organ.hold_exactly(owner_key: string, held: { Handle }, wanted: { Handle }): ()
    if preserved_organ.same_ordered_handles(held, wanted) then
        return
    end
    for index = #held, 1, -1 do
        local organ = held[index]
        if not contains(wanted, organ) then
            preserved_organ.release(owner_key, organ)
            table.remove(held, index)
        end
    end
    for _, organ in wanted do
        if not contains(held, organ) then
            preserved_organ.acquire(owner_key, organ)
            held[#held + 1] = organ
        end
    end
end

-- Append `body`'s seated organic organs to `out`, in socket-id order.
function preserved_organ.collect_corpse_organs(body: Handle, out: { Handle }): ()
    if body.alive ~= true then
        return
    end
    local sockets = sim.sockets(body)
    if sockets == nil then
        return
    end
    local ids: { string } = {}
    for id in sockets do
        ids[#ids + 1] = id
    end
    table.sort(ids)
    for _, id in ids do
        local sock = sockets[id]
        local seated = sock.seated
        if seated ~= false and preserved_organ.can_preserve_tags(sock.tags) then
            out[#out + 1] = seated
        end
    end
end

function preserved_organ.clear_all(organ: Handle): ()
    leases[tostring(organ)] = nil
    apply_preserved(organ, false)
end

function preserved_organ.reset(): ()
    table.clear(leases)
end

return preserved_organ
