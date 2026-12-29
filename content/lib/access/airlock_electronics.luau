-- What a door circuit carries: the access word it grants, the name it
-- passes on and the sides anyone may open it from. They ride the board, the
-- assembly holding it and the finished leaf, so a board pried back out
-- carries what went in. tg code/game/machinery/doors/airlock_electronics.dm:1-122.
local quarter_turns = require("@lib/quarter_turns")

local airlock_electronics = {}

-- `free` is the free sides in SIDES order, comma separated ("" for none).
export type ElectronicsConfig = { access: string, name: string, free: string }
export type AccessChoice = { action: string, word: string, label: string, status: string }
export type SideChoice = { action: string, dir: string, label: string, status: string }

airlock_electronics.PROTOTYPE = "airlock_electronics"
airlock_electronics.ACCESS = "lunatic/tfs:airlock_access"
airlock_electronics.NAME = "lunatic/tfs:airlock_name"
airlock_electronics.FREE = "lunatic/tfs:airlock_free_sides"
airlock_electronics.SIDES = table.freeze({ "north", "south", "east", "west" })
-- "north,south,east,west" is the longest the field holds.
local FREE_MAX_BYTES = 32
local NAME_MAX_BYTES = 128
-- tg masks the board's sides to the leaf's axis (windoor_assembly.dm:385-394).
local AXIS: { [string]: { [string]: boolean } } = {
    north = { north = true, south = true },
    south = { north = true, south = true },
    east = { east = true, west = true },
    west = { east = true, west = true },
}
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
    {
        action = "set_access_science",
        word = "station.science",
        label = "lunatic/tfs:items.airlock_electronics.choose_science",
        status = "lunatic/tfs:items.airlock_electronics.opens_for_science",
    },
    {
        action = "set_access_research_director",
        word = "station.research_director",
        label = "lunatic/tfs:items.airlock_electronics.choose_research_director",
        status = "lunatic/tfs:items.airlock_electronics.opens_for_research_director",
    },
} :: { AccessChoice })

-- tg's "Unrestricted Access" toggles, one per side (airlock_electronics.dm:93-94).
airlock_electronics.SIDE_CHOICES = table.freeze({
    {
        action = "toggle_free_north",
        dir = "north",
        label = "lunatic/tfs:items.airlock_electronics.toggle_free_north",
        status = "lunatic/tfs:items.airlock_electronics.free_north",
    },
    {
        action = "toggle_free_south",
        dir = "south",
        label = "lunatic/tfs:items.airlock_electronics.toggle_free_south",
        status = "lunatic/tfs:items.airlock_electronics.free_south",
    },
    {
        action = "toggle_free_east",
        dir = "east",
        label = "lunatic/tfs:items.airlock_electronics.toggle_free_east",
        status = "lunatic/tfs:items.airlock_electronics.free_east",
    },
    {
        action = "toggle_free_west",
        dir = "west",
        label = "lunatic/tfs:items.airlock_electronics.toggle_free_west",
        status = "lunatic/tfs:items.airlock_electronics.free_west",
    },
} :: { SideChoice })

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

-- The free sides a value names, in SIDES order; anything else is dropped.
function airlock_electronics.free_of(value: any, keep: { [string]: boolean }?): string
    if type(value) ~= "string" or value == "" then
        return ""
    end
    local wrapped = "," .. value .. ","
    local parts: { string } = {}
    for _, dir in airlock_electronics.SIDES do
        if (keep == nil or keep[dir]) and string.find(wrapped, "," .. dir .. ",", 1, true) ~= nil then
            parts[#parts + 1] = dir
        end
    end
    return table.concat(parts, ",")
end

function airlock_electronics.has_side(free: string, dir: string): boolean
    return string.find("," .. free .. ",", "," .. dir .. ",", 1, true) ~= nil
end

-- `free` with `dir` flipped.
function airlock_electronics.toggle_side(free: string, dir: string): string
    if airlock_electronics.has_side(free, dir) then
        local keep: { [string]: boolean } = {}
        for _, side in airlock_electronics.SIDES do
            keep[side] = side ~= dir
        end
        return airlock_electronics.free_of(free, keep)
    end
    return airlock_electronics.free_of(free .. "," .. dir)
end

-- A board built into a frame or a leaf turns with it. A loose board does not:
-- its sides are a setting, named by the compass.
function airlock_electronics.turn(entity: Handle, quarters: number): ()
    local free = airlock_electronics.free_of(text(entity, airlock_electronics.FREE))
    if free == "" or quarters == 0 then
        return
    end
    local turned: { string } = {}
    for _, dir in string.split(free, ",") do
        turned[#turned + 1] = quarter_turns.compass(dir, quarters)
    end
    put(entity, airlock_electronics.FREE, airlock_electronics.free_of(table.concat(turned, ",")))
end

-- Only the sides on a leaf's axis count once it faces `facing`.
function airlock_electronics.on_axis(free: string, facing: string): string
    return airlock_electronics.free_of(free, AXIS[facing] or {})
end

function airlock_electronics.read(entity: Handle): ElectronicsConfig
    return {
        access = text(entity, airlock_electronics.ACCESS),
        name = text(entity, airlock_electronics.NAME),
        free = airlock_electronics.free_of(text(entity, airlock_electronics.FREE)),
    }
end

local function puts(entity: Handle, config: ElectronicsConfig): boolean
    local wrote_access = put(entity, airlock_electronics.ACCESS, config.access)
    local wrote_name = put(entity, airlock_electronics.NAME, config.name)
    local wrote_free = put(entity, airlock_electronics.FREE, config.free)
    return wrote_access and wrote_name and wrote_free
end

-- All or nothing: a config past a field's bound writes nothing, and a write
-- refused anyway puts back what the entity held; false either way.
function airlock_electronics.write(entity: Handle, config: ElectronicsConfig): boolean
    if
        #config.access > airlock_electronics.ACCESS_MAX_BYTES
        or #config.name > NAME_MAX_BYTES
        or #config.free > FREE_MAX_BYTES
    then
        return false
    end
    local before = airlock_electronics.read(entity)
    if puts(entity, config) then
        return true
    end
    puts(entity, before)
    return false
end

function airlock_electronics.forget(entity: Handle): ()
    sim.field.clear({ entity = entity, key = airlock_electronics.ACCESS })
    sim.field.clear({ entity = entity, key = airlock_electronics.NAME })
    sim.field.clear({ entity = entity, key = airlock_electronics.FREE })
end

-- The config a token or record carries, or nil when it carries none.
function airlock_electronics.carried(token: any): ElectronicsConfig?
    if type(token) ~= "table" or type(token.access) ~= "string" or type(token.name) ~= "string" then
        return nil
    end
    return { access = token.access, name = token.name, free = airlock_electronics.free_of(token.free) }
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
        token = { access = config.access, name = config.name, free = config.free },
    }) == nil
end

-- `entity.spawn.done` on the board: copy the minted config onto it.
function airlock_electronics.dress(ev: EntitySpawnDonePayload): ()
    local item, config = ev.entity, airlock_electronics.carried(ev.token)
    if ev.result == "done" and item ~= nil and config ~= nil then
        airlock_electronics.write(item, config)
    end
end

function airlock_electronics.register(): ()
    sim.define("entity_field", airlock_electronics.ACCESS, {
        schema = { kind = "str", max_bytes = airlock_electronics.ACCESS_MAX_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", airlock_electronics.NAME, {
        schema = { kind = "str", max_bytes = NAME_MAX_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", airlock_electronics.FREE, {
        schema = { kind = "str", max_bytes = FREE_MAX_BYTES },
        replicate = "server",
    })
end

return airlock_electronics
