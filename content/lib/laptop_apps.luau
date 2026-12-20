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

-- Write or overwrite `<filename>.app` in `laptop`'s FileStore.
function laptop_apps.write_app(
    laptop: Handle,
    filename: string,
    manifest: AppManifest,
    actor: Handle?,
    token: unknown?
): DocumentWriteRefusal?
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
    if not (uid >= 0 and uid <= MAX_FILE_UID and uid % 1 == 0) then
        return nil
    end
    local doc = sim.documents.read(laptop, if uid == 0 then 0 else uid)
    if doc == nil or doc.ext ~= laptop_apps.EXT then
        return nil
    end
    return laptop_apps.decode(doc.body)
end

-- Whether `laptop`'s FileStore currently holds a valid `.app` file for `app_id`.
function laptop_apps.has_app(laptop: Handle, app_id: string): boolean
    local entries = sim.documents.list(laptop)
    if entries == nil then
        return false
    end
    for _, entry in entries do
        if entry.ext == laptop_apps.EXT then
            local manifest = laptop_apps.read_manifest(laptop, entry.uid)
            if manifest ~= nil and manifest.app == app_id then
                return true
            end
        end
    end
    return false
end

-- List all valid `.app` files installed in `laptop`'s FileStore, sorted by UID.
function laptop_apps.list_installed(
    laptop: Handle,
    resolve_meta: ((string) -> AppMeta?)?
): { InstalledApp }
    local entries = sim.documents.list(laptop)
    local out: { InstalledApp } = {}
    if entries == nil then
        return out
    end
    for _, entry in entries do
        if entry.ext == laptop_apps.EXT then
            local manifest = laptop_apps.read_manifest(laptop, entry.uid)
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
    table.sort(out, function(a: InstalledApp, b: InstalledApp): boolean
        return a.uid < b.uid
    end)
    return out
end

return laptop_apps
