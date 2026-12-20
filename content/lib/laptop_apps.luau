-- Real `.app` file manifest serialization and FileStore queries for laptops.
-- Apps live as ordinary `ext = "app"` files in a laptop's FileStore, so they
-- are visible in Files, copyable to floppies, deletable, and writable via
-- `sim.documents.write`.

local laptop_apps = {}

local MAX_FILE_UID = 0xFFFFFFFF

laptop_apps.EXT = "app"
laptop_apps.MAX_FILE_UID = MAX_FILE_UID

export type AppManifest = {
    app: string,
    service: string,
    target_mac: string?,
    label_key: string?,
}

export type AppMeta = {
    label_key: string?,
    sprite: string?,
}

export type InstalledApp = {
    uid: number,
    name: string,
    app_id: string,
    service: string,
    target_mac: string?,
    label_key: string?,
    sprite: string?,
}

type VerifiedEntry = {
    manifest: AppManifest,
    name: string,
    bytes: number?,
}

local verified_by_laptop: { [string]: { [number]: VerifiedEntry } } = {}

local function record_verified(
    laptop_key: string,
    uid: number,
    name: string,
    bytes: number?,
    manifest: AppManifest
): ()
    local bucket = verified_by_laptop[laptop_key]
    if bucket == nil then
        bucket = {}
        verified_by_laptop[laptop_key] = bucket
    end
    bucket[uid] = {
        manifest = manifest,
        name = name,
        bytes = bytes,
    }
end

local function invalidate_name(laptop_key: string, filename: string): ()
    local bucket = verified_by_laptop[laptop_key]
    if bucket == nil then
        return
    end
    local remaining = false
    for uid, cached in bucket do
        if cached.name == filename then
            bucket[uid] = nil
        else
            remaining = true
        end
    end
    if not remaining then
        verified_by_laptop[laptop_key] = nil
    end
end

local function prune_missing(laptop_key: string, live_uids: { [number]: boolean }): ()
    local bucket = verified_by_laptop[laptop_key]
    if bucket == nil then
        return
    end
    local remaining = false
    for uid in bucket do
        if not live_uids[uid] then
            bucket[uid] = nil
        else
            remaining = true
        end
    end
    if not remaining then
        verified_by_laptop[laptop_key] = nil
    end
end

local function read_verified(laptop: Handle, uid: number): (AppManifest?, string?)
    if not (uid >= 0 and uid <= MAX_FILE_UID and uid % 1 == 0) then
        return nil, nil
    end
    local doc = sim.documents.read(laptop, if uid == 0 then 0 else uid)
    if doc == nil or doc.ext ~= laptop_apps.EXT then
        return nil, nil
    end
    local manifest = laptop_apps.decode(doc.body)
    if manifest == nil then
        return nil, nil
    end
    return manifest, doc.name
end

local function resolve_entry(
    laptop: Handle,
    laptop_key: string,
    entry: DocumentListEntry
): AppManifest?
    local manifest = read_verified(laptop, entry.uid)
    if manifest ~= nil then
        record_verified(laptop_key, entry.uid, entry.name, entry.bytes, manifest)
        return manifest
    end
    local bucket = verified_by_laptop[laptop_key]
    local cached = if bucket ~= nil then bucket[entry.uid] else nil
    if
        cached ~= nil
        and cached.name == entry.name
        and (cached.bytes == nil or cached.bytes == entry.bytes)
    then
        if cached.bytes == nil then
            cached.bytes = entry.bytes
        end
        return cached.manifest
    end
    return nil
end

local function sanitize_value(value: string): string
    local clean = string.gsub(value, "[\r\n]", "")
    return clean
end

local function trim(value: string): string
    local stripped = string.match(value, "^%s*(.-)%s*$")
    return stripped or ""
end

-- Serialize an app manifest into compact `key=value` text lines.
function laptop_apps.encode(manifest: AppManifest): string
    local lines: { string } = {
        "app=" .. sanitize_value(manifest.app),
        "service=" .. sanitize_value(manifest.service),
    }
    if manifest.target_mac ~= nil and manifest.target_mac ~= "" then
        lines[#lines + 1] = "target_mac=" .. sanitize_value(manifest.target_mac)
    end
    if manifest.label_key ~= nil and manifest.label_key ~= "" then
        lines[#lines + 1] = "label_key=" .. sanitize_value(manifest.label_key)
    end
    return table.concat(lines, "\n") .. "\n"
end

-- Parse a `.app` file body into an AppManifest, or nil if invalid.
function laptop_apps.decode(body: string): AppManifest?
    local app_id: string? = nil
    local service: string? = nil
    local target_mac: string? = nil
    local label_key: string? = nil
    for line in string.gmatch(body, "[^\r\n]+") do
        local eq = string.find(line, "=", 1, true)
        if eq ~= nil then
            local key = trim(string.sub(line, 1, eq - 1))
            local value = trim(string.sub(line, eq + 1))
            if value ~= "" then
                if key == "app" then
                    app_id = value
                elseif key == "service" then
                    service = value
                elseif key == "target_mac" then
                    target_mac = value
                elseif key == "label_key" then
                    label_key = value
                end
            end
        end
    end
    local resolved_app = app_id
    local resolved_service = service
    if resolved_app == nil or resolved_service == nil then
        return nil
    end
    return {
        app = resolved_app,
        service = resolved_service,
        target_mac = target_mac,
        label_key = label_key,
    }
end

-- Parse a client-supplied UID string into an integer in `0 ..= u32::MAX`, or nil.
function laptop_apps.parse_uid(raw: unknown): number?
    if type(raw) ~= "string" then
        return nil
    end
    local uid = tonumber(raw)
    if uid == nil or not (uid >= 0 and uid <= MAX_FILE_UID and uid % 1 == 0) then
        return nil
    end
    return if uid == 0 then 0 else uid
end

-- Clear cached verified manifests on round bootstrap.
function laptop_apps.reset(): ()
    table.clear(verified_by_laptop)
end

-- Write or overwrite `<filename>.app` in `laptop`'s FileStore.
function laptop_apps.write_app(
    laptop: Handle,
    filename: string,
    manifest: AppManifest,
    actor: Handle?,
    token: unknown?
): DocumentWriteRefusal?
    invalidate_name(tostring(laptop), filename)
    return sim.documents.write({
        store = laptop,
        name = filename,
        ext = laptop_apps.EXT,
        body = laptop_apps.encode(manifest),
        overwrite = true,
        actor = actor,
        token = token,
    })
end

-- Read and parse one `.app` file by UID from `laptop`'s FileStore.
function laptop_apps.read_manifest(laptop: Handle, uid: number): AppManifest?
    local manifest, name = read_verified(laptop, uid)
    if manifest == nil then
        return nil
    end
    if name ~= nil then
        record_verified(tostring(laptop), if uid == 0 then 0 else uid, name, nil, manifest)
    end
    return manifest
end

-- Whether `laptop`'s FileStore currently holds a valid `.app` file for `app_id`.
function laptop_apps.has_app(laptop: Handle, app_id: string): boolean
    local laptop_key = tostring(laptop)
    local entries = sim.documents.list(laptop)
    if entries == nil then
        verified_by_laptop[laptop_key] = nil
        return false
    end
    local live_uids: { [number]: boolean } = {}
    local found = false
    for _, entry in entries do
        if entry.ext == laptop_apps.EXT then
            live_uids[entry.uid] = true
            local manifest = resolve_entry(laptop, laptop_key, entry)
            if manifest ~= nil and manifest.app == app_id then
                found = true
            end
        end
    end
    prune_missing(laptop_key, live_uids)
    return found
end

-- List all valid `.app` files installed in `laptop`'s FileStore, sorted by UID.
function laptop_apps.list_installed(
    laptop: Handle,
    resolve_meta: ((string) -> AppMeta?)?
): { InstalledApp }
    local laptop_key = tostring(laptop)
    local entries = sim.documents.list(laptop)
    local out: { InstalledApp } = {}
    if entries == nil then
        verified_by_laptop[laptop_key] = nil
        return out
    end
    local live_uids: { [number]: boolean } = {}
    for _, entry in entries do
        if entry.ext == laptop_apps.EXT then
            live_uids[entry.uid] = true
            local manifest = resolve_entry(laptop, laptop_key, entry)
            if manifest ~= nil then
                local meta = if resolve_meta ~= nil then resolve_meta(manifest.app) else nil
                out[#out + 1] = {
                    uid = entry.uid,
                    name = entry.name,
                    app_id = manifest.app,
                    service = manifest.service,
                    target_mac = manifest.target_mac,
                    label_key = if meta ~= nil and meta.label_key ~= nil
                        then meta.label_key
                        else manifest.label_key,
                    sprite = if meta ~= nil then meta.sprite else nil,
                }
            end
        end
    end
    prune_missing(laptop_key, live_uids)
    table.sort(out, function(a: InstalledApp, b: InstalledApp): boolean
        return a.uid < b.uid
    end)
    return out
end

return laptop_apps
