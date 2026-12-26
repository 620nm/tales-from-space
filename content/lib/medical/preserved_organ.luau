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

function preserved_organ.clear_all(organ: Handle): ()
    leases[tostring(organ)] = nil
    apply_preserved(organ, false)
end

function preserved_organ.reset(): ()
    table.clear(leases)
end

return preserved_organ
