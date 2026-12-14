-- What a door circuit carries: the access word it grants and the name it
-- passes on. The same two fields ride the board, the assembly holding it
-- and the finished leaf, so a board pried back out carries what went in.
-- tg code/game/machinery/doors/airlock_electronics.dm:1-122.
local airlock_electronics = {}

export type ElectronicsConfig = { access: string, name: string }
export type AccessChoice = { action: string, word: string, label: string, status: string }

airlock_electronics.PROTOTYPE = "airlock_electronics"
airlock_electronics.ACCESS = "lunatic/tfs:airlock_access"
airlock_electronics.NAME = "lunatic/tfs:airlock_name"
airlock_electronics.RENAME = "rename"
-- tg trims a passed name to 30 characters (airlock_electronics.dm:104-106).
airlock_electronics.NAME_MAX = 30
-- A board carries any word a placement's text knob may (1024 bytes,
-- engine docs/content-schema/placement.md); a longer one is not minted.
airlock_electronics.ACCESS_MAX_BYTES = 1024

-- One requirement word per choice; only grants content/access/station.luau declares.
airlock_electronics.CHOICES = table.freeze({
    {
        action = "set_access_none",
        word = "",
        label = "lunatic/tfs:items.airlock_electronics.choose_none",
        status = "lunatic/tfs:items.airlock_electronics.opens_for_anyone",
    },
    {
        action = "set_access_engineering",
        word = "station.engineering",
        label = "lunatic/tfs:items.airlock_electronics.choose_engineering",
        status = "lunatic/tfs:items.airlock_electronics.opens_for_engineering",
    },
    {
        action = "set_access_medical",
        word = "station.medical",
        label = "lunatic/tfs:items.airlock_electronics.choose_medical",
        status = "lunatic/tfs:items.airlock_electronics.opens_for_medical",
    },
    {
        action = "set_access_security",
        word = "station.security",
        label = "lunatic/tfs:items.airlock_electronics.choose_security",
        status = "lunatic/tfs:items.airlock_electronics.opens_for_security",
    },
    {
        action = "set_access_command",
        word = "station.command",
        label = "lunatic/tfs:items.airlock_electronics.choose_command",
        status = "lunatic/tfs:items.airlock_electronics.opens_for_command",
    },
} :: { AccessChoice })

local function text(entity: Handle, key: string): string
    local value = sim.field.get(entity, key)
    return if type(value) == "string" then value else ""
end

local function put(entity: Handle, key: string, value: string): boolean
    if value == "" then
        return sim.field.clear({ entity = entity, key = key }) == nil
    end
    return sim.field.set({ entity = entity, key = key, value = value }) == nil
end

-- The choice a word names, or nil for a word no choice offers.
function airlock_electronics.choice(word: string): AccessChoice?
    for _, choice in airlock_electronics.CHOICES do
        if choice.word == word then
            return choice
        end
    end
    return nil
end

function airlock_electronics.read(entity: Handle): ElectronicsConfig
    return { access = text(entity, airlock_electronics.ACCESS), name = text(entity, airlock_electronics.NAME) }
end

-- False when either field write is refused; the caller undoes or reports it.
function airlock_electronics.write(entity: Handle, config: ElectronicsConfig): boolean
    local wrote_access = put(entity, airlock_electronics.ACCESS, config.access)
    local wrote_name = put(entity, airlock_electronics.NAME, config.name)
    return wrote_access and wrote_name
end

function airlock_electronics.forget(entity: Handle): ()
    sim.field.clear({ entity = entity, key = airlock_electronics.ACCESS })
    sim.field.clear({ entity = entity, key = airlock_electronics.NAME })
end

-- A typed name: trimmed, at most NAME_MAX characters, and free of what the
-- engine's instance-name rule refuses (C0 and C1 controls, U+2028, U+2029;
-- engine docs/map-properties/placements.md:69-74); nil refuses it.
function airlock_electronics.clean_name(value: string?): string?
    if value == nil then
        return nil
    end
    local trimmed = string.match(value, "^%s*(.-)%s*$") or ""
    local length = utf8.len(trimmed)
    if length == nil or length > airlock_electronics.NAME_MAX then
        return nil
    end
    for _, code in utf8.codes(trimmed) do
        if code < 32 or (code >= 127 and code <= 159) or code == 0x2028 or code == 0x2029 then
            return nil
        end
    end
    return trimmed
end

-- Lays a board carrying `config` on `at`; the item's spawn answer dresses it.
-- A word the board cannot hold mints nothing, never an empty board; false
-- when nothing is minted.
function airlock_electronics.mint(at: TileAddress, config: ElectronicsConfig): boolean
    if #config.access > airlock_electronics.ACCESS_MAX_BYTES then
        return false
    end
    return sim.entity.spawn({
        definition = airlock_electronics.PROTOTYPE,
        at = at,
        token = { access = config.access, name = config.name },
    }) == nil
end

-- `entity.spawn.done` on the board: copy the minted config onto it.
function airlock_electronics.dress(ev: EntitySpawnDonePayload): ()
    local item, token = ev.entity, ev.token
    if ev.result ~= "done" or item == nil or type(token) ~= "table" then
        return
    end
    local access, name = token.access, token.name
    if type(access) == "string" and type(name) == "string" then
        airlock_electronics.write(item, { access = access, name = name })
    end
end

function airlock_electronics.register(): ()
    sim.define("entity_field", airlock_electronics.ACCESS, {
        schema = { kind = "str", max_bytes = airlock_electronics.ACCESS_MAX_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", airlock_electronics.NAME, {
        schema = { kind = "str", max_bytes = 128 },
        replicate = "server",
    })
end

return airlock_electronics
