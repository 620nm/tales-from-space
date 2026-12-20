-- Deterministic registry and server-only ID field for android shells.
-- Maps stable `AND-NNNN` identifiers to live entities via `EntityRef`.

local android_shell = {}

android_shell.SHELL_ID_FIELD = "lunatic/tfs:android_shell_id"
android_shell.TAG = "lunatic/tfs:android_shell"

local MAX_ID_BYTES = 32
local MAX_ID_PROBE = 9999
local ID_PREFIX = "AND-"

local registered = false
local next_seq = 1
local by_id: { [string]: EntityRef } = {}

local function advance_seq_past(id: string): ()
    if string.sub(id, 1, #ID_PREFIX) ~= ID_PREFIX then
        return
    end
    local parsed = tonumber(string.sub(id, #ID_PREFIX + 1))
    if parsed ~= nil and parsed >= 1 and parsed // 1 == parsed and parsed >= next_seq then
        next_seq = parsed + 1
    end
end

-- Declare the android shell tag and server-only shell ID entity field once.
function android_shell.register_fields(): ()
    if registered then
        return
    end
    registered = true
    sim.define("tag", android_shell.TAG, {})
    sim.define("entity_field", android_shell.SHELL_ID_FIELD, {
        schema = { kind = "str", max_bytes = MAX_ID_BYTES },
        replicate = "server",
    })
end

-- Whether `entity` is a live android body or derived android_shell mob.
function android_shell.is_android(entity: Handle?): boolean
    if entity == nil or not entity.alive then
        return false
    end
    if sim.tag.has({ entity = entity, tag = android_shell.TAG }) then
        return true
    end
    local body = sim.body.read(entity)
    return body ~= nil and (body.plan == "android" or body.plan == "android_shell")
end

-- Read the entity's assigned shell ID and re-sync the live lookup table.
function android_shell.id_of(entity: Handle): string?
    if not entity.alive then
        return nil
    end
    local raw: unknown = sim.field.get(entity, android_shell.SHELL_ID_FIELD)
    if type(raw) == "string" and raw ~= "" then
        by_id[raw] = entity:ref()
        advance_seq_past(raw)
        return raw
    end
    return nil
end

-- Return the entity's existing shell ID, or deterministically mint `AND-NNNN`.
function android_shell.ensure_id(entity: Handle): string
    local existing = android_shell.id_of(entity)
    if existing ~= nil then
        return existing
    end
    local minted = ""
    for _ = 1, MAX_ID_PROBE do
        local candidate = string.format("%s%04d", ID_PREFIX, next_seq)
        next_seq += 1
        local held = by_id[candidate]
        if held == nil then
            minted = candidate
            break
        end
        local resolved = sim.resolve(held)
        if resolved == nil or not resolved.alive then
            by_id[candidate] = nil
            minted = candidate
            break
        end
    end
    if minted == "" then
        error("android_shell: exhausted deterministic ID space")
    end
    local refusal = sim.field.set({
        entity = entity,
        key = android_shell.SHELL_ID_FIELD,
        value = minted,
    })
    if refusal ~= nil then
        error("android_shell: failed to store shell ID: " .. refusal)
    end
    by_id[minted] = entity:ref()
    return minted
end

-- Register a spawned or initialized android shell with the registry.
function android_shell.register(entity: Handle): string?
    if not entity.alive or not android_shell.is_android(entity) then
        return nil
    end
    return android_shell.ensure_id(entity)
end

-- Resolve a live android shell handle from its `AND-NNNN` identifier.
function android_shell.resolve(id: string): Handle?
    local ref = by_id[id]
    if ref == nil then
        return nil
    end
    local entity = sim.resolve(ref)
    if entity == nil or not entity.alive then
        by_id[id] = nil
        return nil
    end
    return entity
end

return android_shell
