-- Editor declaration: the pack's single editor surface and the prototypes it
-- previews and parameterizes. Contract: docs/mapping/editor-declarations.md
-- in the engine checkout.
local requirement_words = require("@lib/access/requirement_words")
local belt = require("@lib/process/belt")
local roles = require("@lib/crew/roles")

type PropValue = boolean | number | string
type ShownScale = { scale: number, unit: string }
type PropRow = {
    key: string,
    kind: string,
    label: string,
    group: string?,
    default: PropValue?,
    options: { string }?,
    min: number?,
    max: number?,
    step: number?,
    decimals: number?,
    unit: string?,
    shown: ShownScale?,
    whole: boolean?,
    mouth_side: boolean?,
    side: SideSet?,
    mirror_values: { [string]: string }?,
}
-- The rows of one per-side knob: a region turn or flip moves values along
-- `dir` (engine docs/mapping/editor-declarations.md).
type SideSet = { set: string, dir: string }
type DoorWhen = { paint: string, open: boolean?, bolted: boolean? }
type PreviewRule = { when: DoorWhen?, layers: { string }, direction: string? }
type PresetDecl = { id: string, label: string, properties: { [string]: PropValue } }
type PrototypeDecl = {
    kind: string,
    id: string,
    variant_of: string?,
    mirror: string?,
    section: string?,
    category: string?,
    properties: { PropRow }?,
    previews: { PreviewRule }?,
    presets: { PresetDecl }?,
    keywords: { string }?,
    summary: { string }?,
}
type DoorFamily = { paint: string, door: string, bolt: string, solid_only: boolean? }
type AirlockSpec = { id: string, paint: string, access: string, keywords: { string } }
type WindoorSpec = { id: string, variant_of: string?, keywords: { string } }
type DirectionalWindowSpec = { id: string, sprite: string, variant_of: string?, keywords: { string } }
type EntrySpec = { id: string, keywords: { string }, summary: { string }?, properties: { PropRow }?, mirror: string?, variant_of: string? }
type ComposedOp = { op: string, dx: number, dy: number, dz: number?, preset: string }
type ComposedToolDecl = { id: string, label: string, section: string?, category: string?, ops: { ComposedOp } }
type PaletteSectionDecl = {
    key: string,
    label: string,
    icon: string?,
    categories: { string }?,
    lenses: { string }?,
    bands: { string }?,
}
type PaletteLayoutDecl = {
    sections: { PaletteSectionDecl },
    homes: { [string]: string },
    conduit_sections: { [string]: string }?,
}
type StrataFilterDecl = { layers: { string }?, conduits: { string }?, placed: { string }?, decals: boolean? }
type ViewPresetDecl = { key: string, label: string, lens: string, show: StrataFilterDecl?, dim: { string }? }
type SampleAirReading = { kpa: number, breathKpa: number, tempK: number, hazard: string }
type SampleDoorFlags = { open: boolean, bolted: boolean, emergency: boolean, moving: boolean }
type SampleDeviceRow = {
    mac: string,
    kind: string,
    class: string,
    door: SampleDoorFlags?,
    air: { n: SampleAirReading, s: SampleAirReading }?,
}
type SampleDirectoryRow = { service: string, mac: string, kind: string }
type ControllerSampleEvent = {
    kind: string,
    origin: string?,
    mac: string?,
    sequence: number?,
    engineering: boolean?,
    id: string?,
    operation: string?,
    success: boolean?,
    service: string?,
    request_id: string?,
    payload: { kind: string }?,
}
type ControllerCycleMem = {
    id: string,
    phase: string,
    vent: string,
    close: string,
    open: string,
    inward: boolean,
    mode: string,
}
type ControllerSampleMem = { cy: ControllerCycleMem?, fax: { sequence: number, pending: number }? }
type ControllerSampleEnv = {
    event: ControllerSampleEvent,
    devices: { SampleDeviceRow },
    directory: { SampleDirectoryRow },
    mem: ControllerSampleMem?,
}
type ControllerSample = { label: string, env: ControllerSampleEnv }
type CarrySampleEnv = { content: string, channel: string, source: string, pass: number, mem: { relayed: number }? }
type CarrySample = { label: string, env: CarrySampleEnv }
type ProgramEnvDoc = { name: string, doc: string }

local GROUP_ACCESS = "lunatic/tfs:editor.group.access"
local GROUP_APPEARANCE = "lunatic/tfs:editor.group.appearance"
local GROUP_BEHAVIOR = "lunatic/tfs:editor.group.behavior"
local GROUP_PLUMBING = "lunatic/tfs:editor.group.plumbing"
local GROUP_POWER = "lunatic/tfs:editor.group.power"
local GROUP_SPAWNING = "lunatic/tfs:editor.group.spawning"
local GROUP_STORAGE = "lunatic/tfs:editor.group.storage"

local PROP_ACCESS = "lunatic/tfs:editor.prop.access"
local PROP_BOLTED = "lunatic/tfs:editor.prop.bolted"
local PROP_BROKEN = "lunatic/tfs:editor.prop.broken"
local PROP_CHANNEL = "lunatic/tfs:editor.prop.channel"
local PROP_COLOR = "lunatic/tfs:editor.prop.color"
local PROP_DIR = "lunatic/tfs:editor.prop.dir"
local PROP_EMERGENCY = "lunatic/tfs:editor.prop.emergency"
local PROP_FILTER = "lunatic/tfs:editor.prop.filter"
local PROP_GRANTS = "lunatic/tfs:editor.prop.grants"
local PROP_INVERTED = "lunatic/tfs:editor.prop.inverted"
local PROP_L1 = "lunatic/tfs:editor.prop.l1"
local PROP_L1_RESERVE = "lunatic/tfs:editor.prop.l1_reserve"
local PROP_L2 = "lunatic/tfs:editor.prop.l2"
local PROP_L2_RESERVE = "lunatic/tfs:editor.prop.l2_reserve"
local PROP_L3 = "lunatic/tfs:editor.prop.l3"
local PROP_L3_RESERVE = "lunatic/tfs:editor.prop.l3_reserve"
type GravPortSide = { read cell: string, read key: string }
local GRAV_PORT_SIDES: { read [number]: GravPortSide } = table.freeze({
    table.freeze({ cell = "engine.cell.north", key = "north" }),
    table.freeze({ cell = "engine.cell.east", key = "east" }),
    table.freeze({ cell = "engine.cell.south", key = "south" }),
    table.freeze({ cell = "engine.cell.west", key = "west" }),
})
local GRAV_PORT_CHANNELS: { read [number]: string } = table.freeze({ "l1", "l2", "l3" })
local PROP_LOCKED = "lunatic/tfs:editor.prop.locked"
local PROP_ON = "lunatic/tfs:editor.prop.on"
local PROP_OPEN = "lunatic/tfs:editor.prop.open"
local PROP_PAINT = "lunatic/tfs:editor.prop.paint"
local PROP_PIPE = "lunatic/tfs:editor.prop.pipe"
local PROP_RATIO = "lunatic/tfs:editor.prop.ratio"
local PROP_SERVICE = "lunatic/tfs:editor.prop.service"
local PROP_UNLIMITED = "lunatic/tfs:editor.prop.unlimited"
local PROP_VALVE_OPEN = "lunatic/tfs:editor.prop.valve_open"
local PROP_WELDED = "lunatic/tfs:editor.prop.welded"
local PROP_WHOLE_AIR = "lunatic/tfs:editor.prop.whole_air"

local ACCESS_REQUIREMENT_WORDS = requirement_words.WORDS
local ACCESS_GRANT_WORDS: { string } = {
    "station.engineering",
    "station.medical",
    "station.security",
    "station.command",
    "station.supply",
    "station.captain",
    "tfs_staff.kill",
    "tfs_staff.gib",
    "tfs_staff.possess",
}
local DIR_WORDS: { string } = { "", "north", "south", "east", "west" }
local SIDES: { string } = { "north", "south", "east", "west" }
local PIPE_CHANNELS: { string } = { "l1", "l2", "l3", "l4", "l5" }
local PORT_MODE_WORDS: { string } = { "input", "output", "bidirectional", "ignore" }
local SERVICE_FACTOR_WORDS: { string } = { "1", "5", "9" }
local AIRLOCK_PAINTS: { string } = {
    "public",
    "public_glass",
    "engineering",
    "engineering_glass",
    "interior",
    "interior_glass",
    "titanium",
    "loading",
}
local WIDE_AIRLOCK_PAINTS: { string } = { "interior" }
-- A windoor's two paints are its two hands; its face takes one of four edges.
local WINDOOR_HANDS: { string } = { "left", "right" }
local WINDOOR_FACINGS: { string } = { "south", "west", "north", "east" }
local WINDOOR_SUFFIX: { [string]: string } = { south = "s", west = "w", north = "n", east = "e" }

local DOOR_FAMILIES: { DoorFamily } = {
    { paint = "engineering", door = "door_eng", bolt = "door_bolt_lights" },
    { paint = "interior", door = "door_int", bolt = "door_int_bolt_lights" },
    { paint = "public", door = "door", bolt = "door_bolt_lights" },
    { paint = "loading", door = "door_loading", bolt = "door_bolt_lights", solid_only = true },
    { paint = "titanium", door = "door_titanium", bolt = "door_titanium_bolt_lights", solid_only = true },
}

local function flag_row(key: string, label: string, group: string?, default: boolean): PropRow
    local initial: PropValue? = default
    return { key = key, kind = "bool", label = label, group = group, default = initial }
end

-- A nil default leaves the value to the prototype's `default_props`, which
-- boot reads; a declared default that differs from it fails the load.
local function choice_row(
    key: string,
    label: string,
    group: string?,
    options: { string },
    default: string?
): PropRow
    local initial: PropValue? = default
    local choices: { string }? = options
    return { key = key, kind = "choice", label = label, group = group, options = choices, default = initial }
end

local function words_row(
    key: string,
    label: string,
    group: string?,
    default: string,
    options: { string }?
): PropRow
    local initial: PropValue? = default
    return { key = key, kind = "words", label = label, group = group, default = initial, options = options }
end

local function number_row(
    key: string,
    label: string,
    group: string?,
    default: number,
    min: number,
    max: number,
    step: number?,
    shown: ShownScale?
): PropRow
    local initial: PropValue? = default
    local lo: number? = min
    local hi: number? = max
    return {
        key = key,
        kind = "number",
        label = label,
        group = group,
        default = initial,
        min = lo,
        max = hi,
        step = step,
        shown = shown,
    }
end

local function color_row(key: string, label: string, group: string?, default: string?): PropRow
    local initial: PropValue? = default
    return { key = key, kind = "color", label = label, group = group, default = initial }
end

local function blend_row(key: string, label: string, group: string?, default: string?): PropRow
    local initial: PropValue? = default
    return { key = key, kind = "blend", label = label, group = group, default = initial }
end

local function access_row(default: string): PropRow
    return choice_row("access", PROP_ACCESS, GROUP_ACCESS, ACCESS_REQUIREMENT_WORDS, default)
end

-- The rows both area power boxes take; `lock` keys the box's own lock.
local function area_power_properties(lock: PropRow): { PropRow }
    return {
        lock,
        choice_row("l1", PROP_L1, GROUP_POWER, PORT_MODE_WORDS, nil),
        choice_row("l2", PROP_L2, GROUP_POWER, PORT_MODE_WORDS, nil),
        choice_row("l3", PROP_L3, GROUP_POWER, PORT_MODE_WORDS, nil),
        flag_row("l1_reserve", PROP_L1_RESERVE, GROUP_POWER, false),
        flag_row("l2_reserve", PROP_L2_RESERVE, GROUP_POWER, false),
        flag_row("l3_reserve", PROP_L3_RESERVE, GROUP_POWER, false),
    }
end

local function grav_smes_properties(): { PropRow }
    local rows: { PropRow } = {
        flag_row("unlimited", PROP_UNLIMITED, GROUP_POWER, false),
    }
    for _, side in GRAV_PORT_SIDES do
        for _, channel in GRAV_PORT_CHANNELS do
            local row = choice_row(
                side.cell .. "." .. channel,
                "lunatic/tfs:editor.prop." .. side.key .. "_" .. channel,
                GROUP_POWER,
                PORT_MODE_WORDS,
                nil
            )
            row.side = { set = channel, dir = side.key }
            rows[#rows + 1] = row
        end
    end
    return rows
end

local function grants_row(): PropRow
    local row_group: string? = GROUP_ACCESS
    local choices: { string }? = ACCESS_GRANT_WORDS
    return { key = "grants", kind = "text", label = PROP_GRANTS, group = row_group, options = choices }
end

local function pipe_row(): PropRow
    local row = choice_row("pipe", PROP_PIPE, GROUP_PLUMBING, DIR_WORDS, "")
    row.mouth_side = true
    return row
end

local function dir_row(options: { string }?, group: string?): PropRow
    return choice_row("dir", PROP_DIR, group or GROUP_PLUMBING, options or DIR_WORDS, "")
end

local function channel_row(default: string): PropRow
    return choice_row("channel", PROP_CHANNEL, GROUP_PLUMBING, PIPE_CHANNELS, default)
end

local function ratio_row(default: number): PropRow
    return number_row("ratio", PROP_RATIO, GROUP_BEHAVIOR, default, 0, 1, nil, { scale = 100, unit = "%" })
end

local function airlock_properties(paint: string, access: string): { PropRow }
    return {
        flag_row("open", PROP_OPEN, GROUP_BEHAVIOR, false),
        flag_row("bolted", PROP_BOLTED, GROUP_ACCESS, false),
        flag_row("emergency", PROP_EMERGENCY, GROUP_ACCESS, false),
        choice_row("paint", PROP_PAINT, GROUP_APPEARANCE, AIRLOCK_PAINTS, paint),
        access_row(access),
    }
end

-- The face row takes no default: a face always names its edge. A flip
-- swaps the hand; a turn or flip carries each free side to its new edge.
local function windoor_properties(): { PropRow }
    local hand = choice_row("paint", "lunatic/tfs:editor.windoor.hand", GROUP_APPEARANCE, WINDOOR_HANDS, "left")
    hand.mirror_values = { left = "right", right = "left" }
    local rows: { PropRow } = {
        flag_row("open", PROP_OPEN, GROUP_BEHAVIOR, false),
        hand,
        choice_row("dir", PROP_DIR, GROUP_APPEARANCE, WINDOOR_FACINGS, nil),
        access_row(""),
    }
    for _, dir in { "north", "south", "east", "west" } do
        local free = flag_row("free_" .. dir, "lunatic/tfs:editor.windoor.free_" .. dir, GROUP_ACCESS, false)
        free.side = { set = "free", dir = dir }
        rows[#rows + 1] = free
    end
    return rows
end

local function crate_properties(access: string, locked: boolean): { PropRow }
    return {
        flag_row("locked", PROP_LOCKED, GROUP_ACCESS, locked),
        flag_row("welded", PROP_WELDED, GROUP_ACCESS, false),
        flag_row("broken", PROP_BROKEN, GROUP_BEHAVIOR, false),
        access_row(access),
    }
end

local function closet_properties(): { PropRow }
    return { flag_row("welded", PROP_WELDED, GROUP_ACCESS, false), access_row("") }
end

local function unary_atmos_properties(channel: string, running: boolean?): { PropRow }
    local rows: { PropRow } = { pipe_row(), channel_row(channel) }
    if running ~= nil then
        rows[#rows + 1] = flag_row("on", PROP_ON, GROUP_BEHAVIOR, running)
    end
    return rows
end

local function binary_atmos_properties(channel: string, running: boolean?): { PropRow }
    local rows: { PropRow } = { dir_row(DIR_WORDS, GROUP_PLUMBING), channel_row(channel) }
    if running ~= nil then
        rows[#rows + 1] = flag_row("on", PROP_ON, GROUP_BEHAVIOR, running)
    end
    return rows
end

local function filter_properties(running: boolean, substances: string): { PropRow }
    return {
        dir_row(DIR_WORDS, GROUP_PLUMBING),
        channel_row("l3"),
        flag_row("on", PROP_ON, GROUP_BEHAVIOR, running),
        words_row("filter", PROP_FILTER, GROUP_BEHAVIOR, substances, nil),
    }
end

local function mixer_properties(running: boolean, share: number): { PropRow }
    return {
        dir_row(DIR_WORDS, GROUP_PLUMBING),
        channel_row("l3"),
        flag_row("on", PROP_ON, GROUP_BEHAVIOR, running),
        ratio_row(share),
    }
end

local function scrubber_properties(channel: string, whole_air: boolean, substances: string): { PropRow }
    return {
        pipe_row(),
        channel_row(channel),
        flag_row("on", PROP_ON, GROUP_BEHAVIOR, false),
        words_row("filter", PROP_FILTER, GROUP_BEHAVIOR, substances, nil),
        flag_row("whole_air", PROP_WHOLE_AIR, GROUP_BEHAVIOR, whole_air),
        choice_row("service", PROP_SERVICE, GROUP_BEHAVIOR, SERVICE_FACTOR_WORDS, "1"),
    }
end

-- First match wins, so the most specific condition leads each family.
local function airlock_previews(): { PreviewRule }
    local previews: { PreviewRule } = {}
    for _, family in DOOR_FAMILIES do
        local door, paint = family.door, family.paint
        if not family.solid_only then
            local glass_paint = paint .. "_glass"
            previews[#previews + 1] = { when = { paint = glass_paint, open = true }, layers = { door .. "_glass_open" } }
            previews[#previews + 1] = { when = { paint = glass_paint, bolted = true }, layers = { door .. "_glass", family.bolt } }
            previews[#previews + 1] = { when = { paint = glass_paint }, layers = { door .. "_glass" } }
        end
        previews[#previews + 1] = { when = { paint = paint, open = true }, layers = { door .. "_open" } }
        previews[#previews + 1] = { when = { paint = paint, bolted = true }, layers = { door, family.bolt } }
        previews[#previews + 1] = { when = { paint = paint }, layers = { door } }
    end
    return previews
end

-- Every hand, edge and rest the art draws (assets/sprites/14-windoor.ron).
local function windoor_previews(prefix: string): { PreviewRule }
    local previews: { PreviewRule } = {}
    for _, hand in WINDOOR_HANDS do
        for _, facing in WINDOOR_FACINGS do
            local suffix = WINDOOR_SUFFIX[facing]
            local leaf = prefix .. "_" .. hand
            local aim: string? = facing
            previews[#previews + 1] = { when = { paint = hand, open = true }, direction = aim, layers = { leaf .. "_open_" .. suffix } }
            previews[#previews + 1] = { when = { paint = hand }, direction = aim, layers = { leaf .. "_closed_" .. suffix } }
        end
    end
    return previews
end

local function directional_window_properties(): { PropRow }
    return {
        choice_row("dir", PROP_DIR, GROUP_APPEARANCE, WINDOOR_FACINGS, nil),
    }
end

local function directional_window_previews(prefix: string): { PreviewRule }
    local previews: { PreviewRule } = {}
    for _, facing in WINDOOR_FACINGS do
        local suffix = WINDOOR_SUFFIX[facing]
        local aim: string? = facing
        previews[#previews + 1] = { direction = aim, layers = { prefix .. "_" .. suffix } }
    end
    return previews
end

local prototypes: { PrototypeDecl } = {}

local function add_proto(entry: PrototypeDecl): ()
    prototypes[#prototypes + 1] = entry
end

local function entry(
    id: string,
    keywords: { string },
    summary: { string }?,
    properties: { PropRow }?,
    mirror: string?,
    variant_of: string?
): EntrySpec
    return { id = id, keywords = keywords, summary = summary, properties = properties, mirror = mirror, variant_of = variant_of }
end

local function add_group(kind: string, section: string, category: string?, specs: { EntrySpec }): ()
    local row_section: string? = section
    for _, spec in specs do
        local row_keywords: { string }? = spec.keywords
        add_proto({
            kind = kind,
            id = spec.id,
            mirror = spec.mirror,
            variant_of = spec.variant_of,
            section = row_section,
            category = category,
            keywords = row_keywords,
            summary = spec.summary,
            properties = spec.properties,
        })
    end
end

-- Build: doors, windows, structural frames, and multi-deck stairs.
local AIRLOCK_SPECS: { AirlockSpec } = {
    { id = "airlock", paint = "public", access = "", keywords = { "door", "airlock", "hatch", "bulkhead", "access", "public", "bolted" } },
    { id = "airlock.loading", paint = "loading", access = "station.supply", keywords = { "cargo", "loading", "shuttle", "blast", "door" } },
    { id = "airlock.titanium", paint = "titanium", access = "station.supply", keywords = { "door", "airlock", "titanium", "shuttle", "cargo" } },
    { id = "airlock.engineering", paint = "engineering", access = "station.engineering", keywords = { "door", "airlock", "engineering", "hatch", "access", "bolted" } },
    { id = "airlock.engineering_glass", paint = "engineering_glass", access = "station.engineering", keywords = { "door", "airlock", "engineering", "glass", "window", "access" } },
    { id = "airlock.glass", paint = "public_glass", access = "", keywords = { "door", "airlock", "glass", "window", "public", "access" } },
    { id = "airlock.interior_glass", paint = "interior_glass", access = "", keywords = { "door", "airlock", "interior", "glass", "window", "access" } },
}
for _, spec in AIRLOCK_SPECS do
    local row_keywords: { string }? = spec.keywords
    local row_properties: { PropRow }? = airlock_properties(spec.paint, spec.access)
    local row_previews: { PreviewRule }? = airlock_previews()
    add_proto({
        kind = "structure",
        id = spec.id,
        section = "build",
        category = "doors",
        keywords = row_keywords,
        summary = { "name", "access", "paint", "bolted" },
        properties = row_properties,
        previews = row_previews,
    })
end

-- tg code/game/machinery/doors/windowdoor.dm:496-552: each grade's left and
-- right mapping helpers are the hand row, and secure leaves fold under the
-- base window door in the palette.
local WINDOOR_SPECS: { WindoorSpec } = {
    {
        id = "windoor",
        keywords = { "door", "windoor", "window", "glass", "sliding", "access", "counter" },
    },
    {
        id = "windoor_secure",
        variant_of = "windoor",
        keywords = { "door", "windoor", "window", "glass", "secure", "reinforced", "access" },
    },
}
for _, spec in WINDOOR_SPECS do
    local row_keywords: { string }? = spec.keywords
    local row_properties: { PropRow }? = windoor_properties()
    local row_previews: { PreviewRule }? = windoor_previews(spec.id)
    add_proto({
        kind = "structure",
        id = spec.id,
        variant_of = spec.variant_of,
        section = "build",
        category = "doors",
        keywords = row_keywords,
        summary = { "name", "access", "paint", "dir" },
        properties = row_properties,
        previews = row_previews,
    })
end

add_group("structure", "build", "doors", {
    entry("shuttle_hatch", { "door", "hatch", "titanium", "shuttle", "public" }, { "name", "open", "access", "dir" }, {
        flag_row("open", PROP_OPEN, GROUP_BEHAVIOR, false),
        access_row(""),
        dir_row(DIR_WORDS, GROUP_APPEARANCE),
    }),
    entry("airlock_wide", { "door", "airlock", "wide", "double", "cargo", "bulkhead", "access" }, { "name", "access", "dir", "bolted" }, {
        flag_row("open", PROP_OPEN, GROUP_BEHAVIOR, false),
        flag_row("bolted", PROP_BOLTED, GROUP_ACCESS, false),
        flag_row("emergency", PROP_EMERGENCY, GROUP_ACCESS, false),
        choice_row("paint", PROP_PAINT, GROUP_APPEARANCE, WIDE_AIRLOCK_PAINTS, "interior"),
        access_row(""),
        dir_row(DIR_WORDS, GROUP_APPEARANCE),
    }),
    entry("loading_buttons", { "shuttle", "cargo", "button", "loading", "switch" }, { "name", "mount" }, nil),
    entry("airlock_button", { "button", "airlock", "door", "cycle", "switch", "control" }, { "name", "mount" }, nil),
})

local DIRECTIONAL_WINDOW_SPECS: { DirectionalWindowSpec } = {
    {
        id = "window",
        sprite = "window",
        keywords = { "window", "directional", "glass", "pane", "edge", "counter", "barrier" },
    },
    {
        id = "window_reinforced",
        sprite = "rwindow",
        variant_of = "window",
        keywords = { "window", "directional", "reinforced", "rglass", "glass", "pane", "edge", "security" },
    },
    {
        id = "window_lead",
        sprite = "window_lead",
        variant_of = "window",
        keywords = { "window", "directional", "lead", "glass", "amber", "radiation", "shield", "edge" },
    },
    {
        id = "window_reinforced_lead",
        sprite = "window_reinforced_lead",
        variant_of = "window",
        keywords = { "window", "directional", "lead", "reinforced", "glass", "amber", "radiation", "shield" },
    },
}
for _, spec in DIRECTIONAL_WINDOW_SPECS do
    local row_keywords: { string }? = spec.keywords
    local row_properties: { PropRow }? = directional_window_properties()
    local row_previews: { PreviewRule }? = directional_window_previews(spec.sprite)
    add_proto({
        kind = "structure",
        id = spec.id,
        variant_of = spec.variant_of,
        section = "build",
        category = "windows",
        keywords = row_keywords,
        summary = { "name", "dir" },
        properties = row_properties,
        previews = row_previews,
    })
end
add_group("structure", "build", "frames", {
    entry("berth_console", { "shuttle", "dock", "berth", "console" }, { "name", "state" }, nil),
    entry("flight_panel", { "shuttle", "flight", "panel" }, { "name" }, nil),
    entry("shuttle_seat", { "shuttle", "seat", "chair", "passenger" }, { "name", "dir" }, { dir_row(DIR_WORDS, GROUP_APPEARANCE) }),
    entry("shuttle_tank", { "shuttle", "tank", "jacket" }, { "name" }, nil),
    entry("shuttle_hold", { "shuttle", "oil", "hold", "manifold" }, { "name" }, nil),
    entry("shuttle_heater", { "shuttle", "cargo", "engine", "heater" }, { "name", "dir" }, { dir_row(DIR_WORDS, GROUP_APPEARANCE) }),
    entry("shuttle_engine", { "shuttle", "cargo", "propulsion", "engine" }, { "name", "dir" }, { dir_row(DIR_WORDS, GROUP_APPEARANCE) }),
    entry("shuttle_burst_left", { "shuttle", "cargo", "left", "burst", "engine" }, { "name", "dir" }, { dir_row(DIR_WORDS, GROUP_APPEARANCE) }),
    entry("shuttle_burst_right", { "shuttle", "cargo", "right", "burst", "engine" }, { "name", "dir" }, { dir_row(DIR_WORDS, GROUP_APPEARANCE) }),
    entry("girder", { "girder", "frame", "wall", "construction", "steel" }, { "name", "state" }, nil),
    entry("reinforced_girder", { "girder", "reinforced", "frame", "wall", "plasteel" }, { "name", "state" }, nil),
    entry("wall_frame", { "frame", "wall", "mount", "bracket", "construction" }, { "name", "mount", "state" }, nil),
    entry("reinforced_wall_frame", { "frame", "wall", "reinforced", "construction" }, { "name", "state" }, nil),
    entry("grille_unbolted", { "grille", "frame", "loose", "construction", "metal" }, { "name", "state" }, nil),
    entry("window_pane_unsealed", { "window", "pane", "glass", "frame", "construction" }, { "name", "state" }, nil),
    entry("lead_window_pane_unsealed", { "window", "pane", "glass", "lead", "frame", "construction" }, { "name", "state" }, nil),
    entry("reinforced_window_frame", { "window", "pane", "glass", "reinforced", "frame", "construction" }, { "name", "state" }, nil),
    entry("reinforced_lead_window_frame", { "window", "pane", "glass", "lead", "reinforced", "frame", "construction" }, { "name", "state" }, nil),
    entry("machine_frame", { "frame", "machine", "chassis", "construction" }, { "name", "state" }, nil),
    entry("stationary_tank_frame", { "frame", "tank", "storage", "construction", "atmos" }, { "name", "state" }, nil),
})

add_group("structure", "build", "stairs", {
    entry("stairs", { "stairs", "staircase", "multiz", "level", "steps", "deck" }, { "name", "dir", "state" }, { dir_row(DIR_WORDS, GROUP_APPEARANCE) }),
})

-- Natural: terrain formations and outcrops.
add_group("structure", "natural", "natural", {
    entry("outcrop", { "rock", "boulder", "stone", "terrain", "outcrop", "natural" }, { "name", "color" }, nil),
    entry("outcrop.cluster", { "rock", "boulder", "cluster", "stone", "terrain", "outcrop" }, { "name", "color" }, nil),
})

-- Markers: player and threat spawn markers.
add_group("structure", "markers", "spawns", {
    entry("player_spawn", { "spawn", "player", "crew", "arrival", "start", "marker" }, { "name", "jobs", "roles", "fallback" }, {
        number_row("weight", "lunatic/tfs:editor.player_spawn.weight", GROUP_SPAWNING, 1, 0, 1000000, 1, nil),
        words_row("jobs", "lunatic/tfs:editor.player_spawn.jobs", GROUP_SPAWNING, "", roles.job_filter_options),
        words_row("roles", "lunatic/tfs:editor.player_spawn.roles", GROUP_SPAWNING, "", { "antagonist", "builder", "crew" }),
        flag_row("fallback", "lunatic/tfs:editor.player_spawn.fallback", GROUP_SPAWNING, false),
        flag_row("arrivals", "lunatic/tfs:editor.player_spawn.arrivals", GROUP_SPAWNING, false),
    }),
    entry("threat_spawn", { "spawn", "threat", "hazard", "antagonist", "marker" }, { "name", "weight" }, {
        number_row("weight", "lunatic/tfs:editor.threat_spawn.weight", GROUP_SPAWNING, 1, 0, 1000000, 1, nil),
    }),
})

-- Decor: signs, displays, and lighting.
add_group("structure", "decor", "lighting", {
    entry("floodlight", { "light", "lamp", "mast", "yard", "outdoor", "illumination" }, { "name" }, nil),
    entry("light", { "light", "lamp", "tube", "fixture", "illumination", "power" }, { "name", "mount", "color", "state" }, {
        color_row("color", PROP_COLOR, GROUP_APPEARANCE, nil),
    }),
})

add_group("structure", "decor", "signs", {
    entry("hazard_diamond", { "sign", "placard", "nfpa", "hazard", "diamond", "warning", "blend" }, { "name", "mount", "blend" }, {
        blend_row("blend", "lunatic/tfs:editor.hazard_diamond.blend", GROUP_APPEARANCE, ""),
    }),
    entry("status_display", { "display", "sign", "screen", "status", "alert", "monitor" }, { "name", "mount" }, nil),
    entry("digital_clock", { "clock", "time", "display", "sign", "wall" }, { "name", "mount" }, nil),
})

-- Power: distribution, generation, and network link hubs.
add_group("structure", "power", "distribution", {
    entry("apc", { "apc", "power", "breaker", "panel", "battery", "distribution" }, { "name", "mount", "lock_access", "l1" }, area_power_properties(
        choice_row("lock_access", PROP_ACCESS, GROUP_ACCESS, ACCESS_REQUIREMENT_WORDS, "")
    )),
    entry("apc_no_cell", { "apc", "power", "breaker", "panel", "distribution" }, { "name", "mount", "lock_access", "l1" }, area_power_properties(
        choice_row("lock_access", PROP_ACCESS, GROUP_ACCESS, ACCESS_REQUIREMENT_WORDS, "")
    ), nil, "apc"),
    entry("apn", { "apn", "power", "breaker", "panel", "battery", "distribution", "network", "hub", "link" }, { "name", "mount", "access", "l1" }, area_power_properties(
        access_row("")
    )),
    entry("area_box", { "frame", "power", "network", "construction" }, { "name", "mount", "state" }, nil),
    entry("smes", { "smes", "power", "battery", "storage", "capacitor", "grid", "substation" }, { "name", "l1", "l2", "unlimited" }, {
        flag_row("unlimited", PROP_UNLIMITED, GROUP_POWER, false),
        choice_row("l1", PROP_L1, GROUP_POWER, PORT_MODE_WORDS, nil),
        choice_row("l2", PROP_L2, GROUP_POWER, PORT_MODE_WORDS, nil),
        choice_row("l3", PROP_L3, GROUP_POWER, PORT_MODE_WORDS, nil),
    }),
    entry(
        "grav_smes",
        { "smes", "gravity", "superconducting", "power", "battery", "substation" },
        { "name", "unlimited", "state" },
        grav_smes_properties()
    ),
    entry("utility_outlet_port", { "uop", "outlet", "power", "socket", "cord", "plug", "port" }, { "name", "state" }, nil),
    entry(
        "life_support_power_unit",
        { "lspu", "life", "support", "power", "unit", "pipe", "battery", "relay", "backup", "atmos" },
        { "name", "dir", "cell", "state" },
        {
            dir_row(DIR_WORDS, GROUP_PLUMBING),
            choice_row(
                "cell",
                "lunatic/tfs:editor.life_support_power_unit.cell",
                GROUP_POWER,
                { "", "power_cell", "power_cell.tier_2", "power_cell.tier_3", "power_cell.tier_4", "power_cell.tier_5" },
                ""
            ),
        }
    ),
})

add_group("structure", "power", "generation", {
    entry("generator", { "generator", "power", "source", "electricity", "engine" }, { "name" }, nil),
    entry("solar", { "solar", "panel", "power", "sun", "array", "generator" }, { "name" }, nil),
    entry("steam_core", { "steam", "turbine", "rankine", "rotor", "generator", "power", "engine" }, { "name", "running", "dir", "state" }, {
        flag_row("running", "lunatic/tfs:editor.steam_core.running", GROUP_BEHAVIOR, false),
    }),
    entry("steam_inlet", { "steam", "turbine", "rankine", "inlet", "power", "water" }, { "name", "dir", "state" }, nil),
    entry("steam_exhaust", { "steam", "turbine", "rankine", "exhaust", "condenser", "power" }, { "name", "dir", "state" }, nil),
    entry("grav_emitter", { "emitter", "gravity", "laser", "power", "containment" }, { "name", "dir", "state" }, nil),
    entry("grav_supermagnet", { "supermagnet", "magnet", "gravity", "power", "containment" }, { "name", "dir", "state" }, nil),
    entry("grav_supermagnet_ring", { "supermagnet", "ring", "magnet", "gravity", "power" }, { "name", "dir", "state" }, nil),
})

add_group("structure", "power", "links", {
    entry("access_point", { "access", "point", "ap", "network", "hub", "controller", "disl", "link", "ai", "uplink", "cyborg", "relay" }, { "name", "mount", "access" }, { access_row("") }),
    entry("security_camera", { "camera", "security", "cctv", "monitor", "network", "link" }, { "name", "mount" }, nil),
})

add_group("machine", "power", "links", {
    entry("network_router", { "router", "network", "root", "link", "comms", "hub" }, { "name", "access" }, { access_row("") }),
})

-- Piping: air controls, room fixtures, drainage, inline pipe hardware, and storage vessels.
add_group("structure", "piping", "controls", {
    entry("air_alarm", { "alarm", "air", "atmos", "monitor", "disl" }, { "name", "mount", "lock_access" }, {
        choice_row("lock_access", PROP_ACCESS, GROUP_ACCESS, ACCESS_REQUIREMENT_WORDS, ""),
    }),
    entry("air_sensor", { "sensor", "air", "atmos", "pressure", "temperature", "detector" }, { "name", "mount" }, nil),
    entry("meter", { "meter", "gauge", "pipe", "pressure", "flow", "atmos" }, { "name", "channel", "state" }, { channel_row("l3") }),
})

add_group("structure", "piping", "room", {
    entry("vent", { "vent", "air", "supply", "atmos", "pipe", "pressure" }, { "name", "pipe", "channel", "on" }, unary_atmos_properties("l4", true)),
    entry("vent.layer3", { "vent", "air", "supply", "layer", "layer3", "l3", "atmos", "pipe", "pressure" }, { "name", "pipe", "channel", "on" }, unary_atmos_properties("l3", true)),
    entry("air_scrubber", { "scrubber", "air", "waste", "filter", "co2", "atmos", "pipe" }, { "name", "pipe", "channel", "filter" }, scrubber_properties("l2", false, "co2")),
    entry("air_scrubber.layer3", { "scrubber", "air", "waste", "layer", "layer3", "l3", "filter", "co2", "atmos", "pipe" }, { "name", "pipe", "channel", "filter" }, scrubber_properties("l3", false, "co2")),
    entry("air_injector", { "injector", "air", "atmos", "pipe", "supply", "gas" }, { "name", "pipe", "channel", "on" }, unary_atmos_properties("l3", false)),
    entry("passive_vent", { "vent", "passive", "grille", "air", "atmos", "pipe" }, { "name", "pipe", "channel", "on" }, unary_atmos_properties("l3", true)),
    entry("bidirectional_vent", { "vent", "bidirectional", "airlock", "cycle", "atmos", "pump" }, { "name", "dir", "on" }, {
        dir_row(DIR_WORDS, GROUP_PLUMBING),
        flag_row("on", PROP_ON, GROUP_BEHAVIOR, false),
    }),
})

add_group("structure", "piping", "drainage", {
    entry("floor_drain", { "drain", "floor", "liquid", "water", "plumbing", "atmos" }, { "name", "pipe", "channel", "on" }, unary_atmos_properties("l3", true)),
    entry("scupper", { "scupper", "drain", "wall", "liquid", "plumbing", "atmos" }, { "name", "mount", "pipe", "channel" }, unary_atmos_properties("l3", true)),
    entry("sump_pump", { "sump", "pump", "drain", "liquid", "water", "atmos" }, { "name", "pipe", "channel", "on" }, scrubber_properties("l3", true, "")),
    entry("liquid_pump", { "pump", "liquid", "water", "brass", "feedwater", "pipe", "atmos" }, { "name", "dir", "channel", "on" }, binary_atmos_properties("l3", false)),
    entry("intake", { "intake", "pump", "submersible", "tholin", "slurry", "hatch", "pole", "liquid", "water", "drain", "pipe" }, { "name", "pipe" }, { pipe_row() }),
})

add_group("structure", "piping", "inline", {
    entry("pump", { "pump", "pressure", "gas", "pipe", "atmos", "inline" }, { "name", "dir", "channel", "on" }, binary_atmos_properties("l3", false)),
    entry("volume_pump", { "pump", "volume", "volumetric", "gas", "pipe", "atmos" }, { "name", "dir", "channel", "on" }, binary_atmos_properties("l3", false)),
    entry("manual_valve", { "valve", "manual", "shutoff", "pipe", "atmos", "hand" }, { "name", "dir", "channel", "on" }, binary_atmos_properties("l3", false)),
    entry("digital_valve", { "valve", "digital", "remote", "shutoff", "pipe", "atmos" }, { "name", "dir", "channel", "on" }, binary_atmos_properties("l3", false)),
    entry("filter", { "filter", "sieve", "gas", "pipe", "atmos", "trinary" }, { "name", "dir", "filter" }, filter_properties(false, ""), "filter.flipped"),
    entry("filter.co2", { "filter", "co2", "carbon", "gas", "pipe", "atmos" }, { "name", "dir", "filter" }, filter_properties(true, "co2"), "filter.co2_flipped"),
    entry("filter.co2_flipped", { "filter", "co2", "carbon", "flipped", "mirrored", "gas", "pipe", "atmos" }, { "name", "dir", "filter" }, filter_properties(true, "co2"), "filter.co2"),
    entry("filter.n2", { "filter", "n2", "nitrogen", "gas", "pipe", "atmos" }, { "name", "dir", "filter" }, filter_properties(true, "n2"), "filter.n2_flipped"),
    entry("filter.n2_flipped", { "filter", "n2", "nitrogen", "flipped", "mirrored", "gas", "pipe", "atmos" }, { "name", "dir", "filter" }, filter_properties(true, "n2"), "filter.n2"),
    entry("filter.flipped", { "filter", "flipped", "mirrored", "gas", "pipe", "atmos" }, { "name", "dir", "filter" }, filter_properties(false, ""), "filter"),
    entry("mixer", { "mixer", "blend", "gas", "pipe", "atmos", "trinary" }, { "name", "dir", "ratio" }, mixer_properties(false, 0.5), "mixer.flipped"),
    entry("mixer.airmix", { "mixer", "airmix", "air", "breathable", "pipe", "atmos" }, { "name", "dir", "ratio" }, mixer_properties(true, 0.79), "mixer.airmix_flipped"),
    entry("mixer.airmix_flipped", { "mixer", "airmix", "air", "breathable", "flipped", "mirrored", "pipe", "atmos" }, { "name", "dir", "ratio" }, mixer_properties(true, 0.79), "mixer.airmix"),
    entry("mixer.flipped", { "mixer", "flipped", "mirrored", "gas", "pipe", "atmos" }, { "name", "dir", "ratio" }, mixer_properties(false, 0.5), "mixer"),
    entry("passive_gate", { "gate", "passive", "check", "oneway", "pipe", "atmos" }, { "name", "dir", "channel", "on" }, binary_atmos_properties("l3", false)),
    entry("pressure_valve", { "valve", "pressure", "relief", "pipe", "atmos" }, { "name", "dir", "channel", "on" }, binary_atmos_properties("l3", false)),
    entry("temperature_gate", { "gate", "temperature", "thermal", "pipe", "atmos" }, { "name", "dir", "channel", "inverted" }, {
        dir_row(DIR_WORDS, GROUP_PLUMBING),
        channel_row("l3"),
        flag_row("on", PROP_ON, GROUP_BEHAVIOR, false),
        flag_row("inverted", PROP_INVERTED, GROUP_BEHAVIOR, false),
    }),
    entry("temperature_pump", { "pump", "temperature", "thermal", "heat", "pipe", "atmos" }, { "name", "dir", "channel", "ratio" }, {
        dir_row(DIR_WORDS, GROUP_PLUMBING),
        channel_row("l3"),
        flag_row("on", PROP_ON, GROUP_BEHAVIOR, false),
        ratio_row(0.0),
    }),
    entry("heat_exchanger", { "heat", "exchanger", "radiator", "thermal", "pipe", "atmos" }, { "name", "pipe", "channel" }, unary_atmos_properties("l3", nil)),
    entry("color_adapter", { "adapter", "color", "paint", "pipe", "atmos", "manifold" }, { "name", "dir", "channel" }, binary_atmos_properties("l3", nil)),
    entry("layer_adapter", { "adapter", "layer", "manifold", "pipe", "atmos" }, { "name", "dir" }, { dir_row(DIR_WORDS, GROUP_PLUMBING) }),
    entry("radiator_junction", { "radiator", "junction", "adapter", "thermal", "pipe", "atmos" }, { "name", "dir", "channel" }, binary_atmos_properties("l3", nil)),
    entry("connector_port", { "connector", "port", "canister", "dock", "pipe", "atmos" }, { "name", "pipe", "channel" }, unary_atmos_properties("l3", nil)),
    entry("thermomachine", { "thermomachine", "freezer", "heater", "cooling", "thermal", "atmos" }, { "name", "pipe", "channel", "on" }, unary_atmos_properties("l3", false)),
    entry("thermomachine.fullupgrade", { "thermomachine", "upgraded", "freezer", "heater", "thermal", "atmos" }, { "name", "pipe", "channel", "on" }, unary_atmos_properties("l3", false)),
    entry("evaporator", { "evaporator", "condenser", "boil", "distill", "pipe", "atmos" }, { "name", "dir", "inverted" }, {
        choice_row("dir", PROP_DIR, GROUP_PLUMBING, SIDES, "east"),
        flag_row("inverted", "lunatic/tfs:editor.reflection_chamber.inverted", GROUP_BEHAVIOR, false),
    }),
})

add_group("structure", "piping", "storage", {
    entry("canister", { "canister", "gas", "bottle", "tank", "pressure", "atmos", "portable" }, { "name", "blend", "open", "color" }, {
        flag_row("open", PROP_VALVE_OPEN, GROUP_PLUMBING, false),
        color_row("color", PROP_COLOR, GROUP_APPEARANCE, "#C6C0B5"),
    }),
    entry("dewar", { "dewar", "cryo", "liquid", "bottle", "tank", "atmos", "portable" }, { "name", "blend", "open", "unlimited" }, {
        flag_row("open", PROP_VALVE_OPEN, GROUP_PLUMBING, false),
    }),
    entry("stationary_tank", { "tank", "stationary", "storage", "gas", "pressure", "atmos" }, { "name", "blend", "channel", "color" }, {
        dir_row(DIR_WORDS, GROUP_PLUMBING),
        channel_row("l3"),
        color_row("color", PROP_COLOR, GROUP_APPEARANCE, "#B6BEC2"),
        flag_row("unlimited", PROP_UNLIMITED, GROUP_STORAGE, false),
    }),
})

-- Furniture: tables, racks, lockers, crates, and freezers.
add_group("structure", "furniture", "tables", {
    entry("table", { "table", "desk", "counter", "surface", "furniture" }, { "name" }, nil),
    entry("wood_table", { "table", "wood", "desk", "furniture" }, { "name" }, nil),
    entry("reinforced_table", { "table", "reinforced", "steel", "desk", "furniture" }, { "name", "state" }, nil),
    entry("table_frame", { "table", "frame", "construction", "furniture" }, { "name" }, nil),
    entry("rack", { "rack", "shelf", "storage", "furniture" }, { "name" }, nil),
})

add_group("structure", "furniture", "storage", {
    entry("locker", { "locker", "closet", "cabinet", "storage", "furniture" }, { "name", "access", "state" }, closet_properties()),
    entry("locker.tools", { "locker", "tools", "closet", "engineering", "storage" }, { "name", "access", "state" }, closet_properties()),
    entry("crate", { "crate", "box", "cargo", "container", "storage" }, { "name", "access", "locked", "state" }, crate_properties("", false)),
    entry("crate.medical", { "crate", "medical", "cargo", "storage" }, { "name", "access", "locked", "state" }, crate_properties("", false)),
    entry("crate.engineering", { "crate", "engineering", "cargo", "storage" }, { "name", "access", "locked", "state" }, crate_properties("", false)),
    entry("crate.science", { "crate", "science", "research", "cargo", "storage" }, { "name", "access", "locked", "state" }, crate_properties("", false)),
    entry("crate.hydroponics", { "crate", "hydroponics", "botany", "plants", "cargo", "storage" }, { "name", "access", "locked", "state" }, crate_properties("", false)),
    entry("crate.internals", { "crate", "internals", "oxygen", "breath", "emergency", "storage" }, { "name", "access", "locked", "state" }, crate_properties("", false)),
    entry("crate.secure", { "crate", "secure", "locked", "command", "cargo", "storage" }, { "name", "access", "locked", "state" }, crate_properties("station.command", true)),
    entry("freezer", { "freezer", "cold", "cryo", "storage", "medical" }, { "name", "access", "state" }, closet_properties()),
    entry("freezer.blood", { "freezer", "blood", "medical", "cold", "storage" }, { "name", "access", "state" }, closet_properties()),
    entry("suit_storage_unit", { "suit", "storage", "eva", "space", "locker", "cabinet", "empty" }, { "name", "state" }, nil),
    entry("suit_storage_unit.hea", { "suit", "storage", "hea", "hazard", "eva", "space", "helmet", "locker" }, { "name", "state" }, nil),
})

-- Machines: medical fixtures, process plants, computers, vendors, and comms.
add_group("structure", "machines", "medical", {
    entry("cadaver_chamber", { "cadaver", "morgue", "tray", "medical", "storage", "body" }, { "name", "access", "state" }, { access_row("") }),
    entry("optable", { "operating", "table", "surgery", "medical", "bed" }, { "name" }, nil),
    entry("iv_drip", { "iv", "drip", "medical", "infusion", "blood" }, { "name", "state" }, nil),
})

add_group("structure", "machines", "process", {
    entry("chem_heater", { "heater", "chemistry", "beaker", "thermal", "medical" }, { "name" }, nil),
    entry("conveyor_belt", { "conveyor", "belt", "cargo", "transport", "line" }, { "name", "dir", "conveyance_running" }, {
        dir_row(DIR_WORDS, GROUP_APPEARANCE),
        flag_row("conveyance_running", "lunatic/tfs:editor.prop.on", GROUP_BEHAVIOR, true),
        flag_row("conveyance_reversed", "lunatic/tfs:editor.belt.reversed", GROUP_BEHAVIOR, false),
        number_row("conveyance_seconds_per_tile", "lunatic/tfs:editor.belt.pace", GROUP_BEHAVIOR, belt.STOCK_SECONDS, belt.FASTEST_SECONDS, belt.SLOWEST_SECONDS, 0.1),
    }),
    entry("belt_lever", { "conveyor", "belt", "lever", "switch", "control" }, { "name", "one_way" }, {
        flag_row("one_way", "lunatic/tfs:editor.belt.one_way", GROUP_BEHAVIOR, false),
    }),
    entry("belt_button", { "conveyor", "belt", "button", "switch", "control" }, { "name", "mount" }, nil),
    entry("crusher", { "crusher", "press", "hydraulic", "piston", "process" }, { "name" }, nil),
    entry("electrolyzer", { "electrolyzer", "electrolysis", "water", "hydrogen", "oxygen", "process", "atmos" }, { "name", "on", "inverted", "state" }, {
        choice_row("dir", PROP_DIR, GROUP_PLUMBING, SIDES, "east"),
        flag_row("on", PROP_ON, GROUP_BEHAVIOR, false),
        flag_row("inverted", "lunatic/tfs:editor.electrolyzer.inverted", GROUP_BEHAVIOR, false),
    }),
    entry("pyrolyzer", { "pyrolyzer", "furnace", "naphtha", "tholin", "slurry", "methane", "plastic", "fuel", "pipe", "process" }, { "name", "on", "inverted", "state" }, {
        choice_row("dir", PROP_DIR, GROUP_PLUMBING, SIDES, "east"),
        flag_row("on", PROP_ON, GROUP_BEHAVIOR, false),
        flag_row("inverted", "lunatic/tfs:editor.reflection_chamber.inverted", GROUP_BEHAVIOR, false),
    }),
    entry("reflection_chamber", { "reflection", "chamber", "optics", "process", "atmos" }, { "name", "engaged", "inverted", "state" }, {
        choice_row("dir", PROP_DIR, GROUP_PLUMBING, SIDES, "east"),
        flag_row("engaged", "lunatic/tfs:editor.reflection_chamber.engaged", GROUP_BEHAVIOR, false),
        flag_row("inverted", "lunatic/tfs:editor.reflection_chamber.inverted", GROUP_BEHAVIOR, false),
    }),
})

-- Leave `category` nil on machine and item entries so each prototype's own
-- file owns its category path inside the declared section.
add_group("machine", "machines", nil, {
    entry("transceiver", { "transceiver", "radio", "relay", "comms", "tower", "disl", "carry" }, { "name" }, nil),
    entry("transceiver.common", { "transceiver", "radio", "common", "relay", "comms", "tower" }, { "name" }, nil),
    entry("transceiver.engineering", { "transceiver", "radio", "engineering", "wrench", "relay", "comms" }, { "name" }, nil),
    entry("transceiver.medical", { "transceiver", "radio", "medical", "lifeline", "relay", "comms" }, { "name" }, nil),
    entry("transceiver.security", { "transceiver", "radio", "security", "watchline", "relay", "comms" }, { "name" }, nil),
    entry("transceiver.command", { "transceiver", "radio", "command", "charter", "relay", "comms" }, { "name" }, nil),
    entry("programming_terminal", { "terminal", "computer", "programming", "disl", "editor", "script" }, { "name" }, nil),
    entry("operating_computer", { "computer", "operating", "surgery", "medical", "console" }, { "name" }, nil),
    entry("turbine_computer", { "computer", "turbine", "power", "generator", "console", "control" }, { "name" }, nil),
    entry("security_camera_console", { "computer", "security", "camera", "cctv", "console", "monitor" }, { "name" }, nil),
    entry("chem_dispenser", { "dispenser", "chemistry", "beaker", "medical", "mixer", "substances" }, { "name" }, nil),
    entry("chem_packager", { "packager", "chemistry", "pills", "patches", "medical" }, { "name" }, nil),
    entry("fax", { "fax", "paper", "office", "comms", "message", "printer" }, { "name" }, nil),
    entry("photocopier", { "photocopier", "copier", "paper", "office", "printer" }, { "name" }, nil),
    entry("vendor", { "vendor", "vending", "snack", "food", "machine" }, { "name" }, nil),
    entry("tool_vendor", { "vendor", "vending", "tools", "engineering" }, { "name" }, nil),
    entry("games_vendor", { "vendor", "vending", "games", "arcade", "recreation" }, { "name" }, nil),
    entry("nanomed_plus", { "vendor", "medical", "nanomed", "supplies", "firstaid" }, { "name" }, nil),
    entry("chemdrobe", { "vendor", "wardrobe", "chemistry", "clothing", "medical" }, { "name" }, nil),
    entry("pipe_dispenser", { "dispenser", "pipe", "atmos", "plumbing", "fittings" }, { "name" }, nil),
    entry("tv", { "tv", "television", "screen", "monitor", "media" }, { "name" }, nil),
})

-- Equipment: ID cards with access grants, portable electronics, override
-- cards, and gas bottles.
add_group("item", "equipment", nil, {
    entry("id_assistant", { "id", "card", "badge", "access", "assistant", "crew" }, { "name", "grants" }, { grants_row() }),
    entry("id_captain", { "id", "card", "badge", "access", "captain", "command" }, { "name", "grants" }, { grants_row() }),
    entry("id_engineering", { "id", "card", "badge", "access", "engineering", "engineer" }, { "name", "grants" }, { grants_row() }),
    entry("id_medical", { "id", "card", "badge", "access", "medical", "doctor" }, { "name", "grants" }, { grants_row() }),
    entry("id_security", { "id", "card", "badge", "access", "security", "officer" }, { "name", "grants" }, { grants_row() }),
    entry("doorjack", { "doorjack", "override", "card", "hack", "door", "windoor", "electronics" }, { "name" }, nil),
    entry("laptop", { "laptop", "computer", "portable", "programming", "disl", "terminal" }, { "name", "open", "powered" }, {
        flag_row("open", "lunatic/tfs:editor.laptop.open", GROUP_BEHAVIOR, false),
        flag_row("powered", "lunatic/tfs:editor.laptop.powered", GROUP_BEHAVIOR, false),
    }),
    entry("emergency_tank", { "tank", "emergency", "internals", "air", "breath", "gas" }, { "name", "blend", "unlimited" }, nil),
    entry("emergency_tank.oxygen", { "tank", "emergency", "oxygen", "o2", "internals", "breath" }, { "name", "blend", "unlimited" }, nil),
    entry("oxygen_tank", { "tank", "oxygen", "o2", "internals", "breath", "gas" }, { "name", "blend", "unlimited" }, nil),
    entry("eva_suit", { "suit", "eva", "space", "vacuum", "clothing" }, { "name" }, nil),
    entry("hea_suit", { "suit", "hea", "hazard", "space", "vacuum", "clothing" }, { "name" }, nil),
    entry("hea_helmet", { "helmet", "hea", "hazard", "headlamp", "light", "clothing" }, { "name" }, nil),
    entry("battery", { "battery", "megacell", "cell", "power", "charge", "electronics" }, { "name" }, nil),
    entry("power_cell", { "cell", "battery", "power", "charge", "electronics" }, { "name" }, nil),
    entry("power_cell.tier_2", { "cell", "battery", "power", "high", "capacity", "electronics" }, { "name" }, nil, nil, "power_cell"),
    entry("power_cell.tier_3", { "cell", "battery", "power", "super", "capacity", "electronics" }, { "name" }, nil, nil, "power_cell"),
    entry("power_cell.tier_4", { "cell", "battery", "power", "hyper", "capacity", "electronics" }, { "name" }, nil, nil, "power_cell"),
    entry("power_cell.tier_5", { "cell", "battery", "power", "bluespace", "capacity", "electronics" }, { "name" }, nil, nil, "power_cell"),
})
add_group("item", "equipment", "tools", {
    entry("mecha_hydraulic_clamp", { "clamp", "hydraulic", "mecha", "ripley", "cargo", "tool" }, { "name" }, nil),
})

-- Mobs: assembled robotic shells and creatures placed directly on levels.
add_group("mob", "mobs", "robotics", {
    entry(
        "android_shell",
        { "android", "robot", "silicon", "shell", "assembled", "mob" },
        { "id" },
        nil
    ),
})

-- The devils are drawn by facing alone, so the palette shows them from the south.
local DEVIL_SPECS: { EntrySpec } = {
    entry("devil", { "devil", "demon", "hell", "creature", "mob" }, { "id" }, nil),
    entry("arch_devil", { "arch", "devil", "demon", "hell", "creature", "mob" }, { "id" }, nil),
}
for _, spec in DEVIL_SPECS do
    local row_keywords: { string }? = spec.keywords
    local row_previews: { PreviewRule }? = { { layers = { spec.id .. "_s" } } }
    add_proto({
        kind = "mob",
        id = spec.id,
        section = "mobs",
        category = "robotics",
        keywords = row_keywords,
        summary = spec.summary,
        previews = row_previews,
    })
end
add_proto({
    kind = "mob",
    id = "ripley_mki",
    section = "mobs",
    category = "robotics",
    keywords = { "ripley", "mech", "exosuit", "aplu", "cargo", "mob" },
    summary = { "id" },
    previews = { { layers = { "ripley_s" } } },
})

local composed_tools: { ComposedToolDecl } = {}

local palette_layout: PaletteLayoutDecl = {
    sections = {
        {
            key = "build",
            label = "lunatic/tfs:editor.section.build",
            icon = "wall",
            categories = { "floors", "walls", "windows", "doors", "frames", "stairs" },
            bands = { "open_air", "terrain" },
        },
        {
            key = "natural",
            label = "lunatic/tfs:editor.section.natural",
            icon = "terrain_silicate_rough_flat_1",
            categories = { "ground/level", "ground/shape", "ground/material", "ground/cover", "ground/liquid", "terrain", "natural" },
            bands = { "subterrain", "terrain" },
        },
        {
            key = "piping",
            label = "lunatic/tfs:editor.section.piping",
            icon = "vent_off",
            categories = {
                "pipe/standard",
                "pipe/adapter",
                "pipe/radiator_pipe",
                "atmospheres",
                "supplies",
                "matter_blends",
                "controls",
                "room",
                "drainage",
                "inline",
                "storage",
            },
            lenses = { "subfloor", "blend" },
        },
        {
            key = "power",
            label = "lunatic/tfs:editor.section.power",
            icon = "apc",
            categories = { "power/cable", "power/hub", "distribution", "generation", "links" },
            lenses = { "subfloor", "device_links" },
        },
        {
            key = "machines",
            label = "lunatic/tfs:editor.section.machines",
            icon = "chem_dispenser",
            categories = { "medical", "chemistry", "process", "computers", "vendors", "office", "fabrication", "comms", "kitchen" },
        },
        {
            key = "furniture",
            label = "lunatic/tfs:editor.section.furniture",
            icon = "locker",
            categories = { "tables", "seating", "beds", "storage" },
        },
        {
            key = "equipment",
            label = "lunatic/tfs:editor.section.equipment",
            icon = "toolbox",
            categories = {
                "tools",
                "wearables",
                "medical",
                "security",
                "fittings",
                "machine components",
                "parts",
                "containers",
                "food",
                "weapons",
            },
        },
        {
            key = "mobs",
            label = "lunatic/tfs:editor.section.mobs",
            icon = "android",
            categories = { "robotics", "mobs" },
        },
        {
            key = "markers",
            label = "lunatic/tfs:editor.section.markers",
            icon = "marker_player_spawn",
            categories = { "spawns" },
        },
        {
            key = "decor",
            label = "lunatic/tfs:editor.section.decor",
            icon = "nfpa_704_placard",
            categories = { "decals", "signs", "posters", "lighting" },
        },
    },
    homes = {
        compositions = "build",
        terrain = "natural",
        matter_blends = "piping",
        conduits = "power",
        decals = "decor",
        structures = "build",
        machines = "machines",
        items = "equipment",
        mobs = "mobs",
    },
    conduit_sections = {
        power = "power",
        pipe = "piping",
    },
}

local views: { ViewPresetDecl } = {
    { key = "piping", label = "lunatic/tfs:editor.view.piping", lens = "subfloor", show = { conduits = { "pipe" } }, dim = { "placed", "decals" } },
    { key = "power", label = "lunatic/tfs:editor.view.power", lens = "subfloor", show = { conduits = { "power" } }, dim = { "placed", "decals" } },
    { key = "links", label = "lunatic/tfs:editor.view.links", lens = "device_links", dim = { "decals", "item" } },
    { key = "atmosphere", label = "lunatic/tfs:editor.view.atmosphere", lens = "blend", dim = { "placed", "decals" } },
}

local SAMPLE_AIRLOCK_DEVICES: { SampleDeviceRow } = {
    {
        mac = "02-00-00-00-00-01",
        kind = "door",
        class = "atmos",
        door = { open = false, bolted = false, emergency = false, moving = false },
        air = {
            n = { kpa = 101.3, breathKpa = 21.3, tempK = 293.15, hazard = "none" },
            s = { kpa = 101.3, breathKpa = 21.3, tempK = 293.15, hazard = "none" },
        },
    },
    {
        mac = "02-00-00-00-00-02",
        kind = "door",
        class = "atmos",
        door = { open = false, bolted = false, emergency = false, moving = false },
        air = {
            n = { kpa = 101.3, breathKpa = 21.3, tempK = 293.15, hazard = "none" },
            s = { kpa = 0.0, breathKpa = 0.0, tempK = 2.7, hazard = "none" },
        },
    },
    { mac = "02-00-00-00-00-03", kind = "vent", class = "atmos" },
    { mac = "02-00-00-00-00-04", kind = "button", class = "control_button" },
    { mac = "02-00-00-00-00-05", kind = "button", class = "control_button" },
}

local SAMPLE_DIRECTORY: { SampleDirectoryRow } = {
    { service = "fax.print", mac = "02-00-00-00-00-10", kind = "fax" },
    { service = "fax.send", mac = "02-00-00-00-00-10", kind = "fax" },
    { service = "fax.send", mac = "02-00-00-00-00-11", kind = "fax" },
    { service = "turbine.control", mac = "02-00-00-00-00-12", kind = "turbine" },
}

local controller_samples: { ControllerSample } = {
    {
        label = "lunatic/tfs:editor.program.sample.controller.boot",
        env = { event = { kind = "boot", origin = "map" }, devices = SAMPLE_AIRLOCK_DEVICES, directory = SAMPLE_DIRECTORY },
    },
    {
        label = "lunatic/tfs:editor.program.sample.controller.button",
        env = {
            event = { kind = "button", mac = "02-00-00-00-00-04", sequence = 1, engineering = true },
            devices = SAMPLE_AIRLOCK_DEVICES,
            directory = SAMPLE_DIRECTORY,
        },
    },
    {
        label = "lunatic/tfs:editor.program.sample.controller.door_closed",
        env = {
            event = { kind = "door", mac = "02-00-00-00-00-02", id = "1:close", operation = "close", success = true },
            devices = SAMPLE_AIRLOCK_DEVICES,
            directory = SAMPLE_DIRECTORY,
            mem = {
                cy = {
                    id = "1",
                    phase = "close",
                    vent = "02-00-00-00-00-03",
                    close = "02-00-00-00-00-02",
                    open = "02-00-00-00-00-01",
                    inward = true,
                    mode = "pump",
                },
            },
        },
    },
    {
        label = "lunatic/tfs:editor.program.sample.controller.service_reply",
        env = {
            event = { kind = "service", service = "fax.print", request_id = "fax:1", payload = { kind = "fax.printed" } },
            devices = SAMPLE_AIRLOCK_DEVICES,
            directory = SAMPLE_DIRECTORY,
            mem = { fax = { sequence = 1, pending = 1 } },
        },
    },
}

local controller_env_docs: { ProgramEnvDoc } = {
    { name = "event", doc = "lunatic/tfs:editor.program.env.controller.event" },
    { name = "devices", doc = "lunatic/tfs:editor.program.env.controller.devices" },
    { name = "directory", doc = "lunatic/tfs:editor.program.env.controller.directory" },
    { name = "mem", doc = "lunatic/tfs:editor.program.env.controller.mem" },
}

local carry_samples: { CarrySample } = {
    {
        label = "lunatic/tfs:editor.program.sample.carry.common",
        env = { content = "All decks report nominal pressure.", channel = "Common", source = "Chief Engineer", pass = 1 },
    },
    {
        label = "lunatic/tfs:editor.program.sample.carry.engineering",
        env = { content = "Distribution line pressure low in aft corridor.", channel = "Wrench", source = "Station Engineer", pass = 1 },
    },
    {
        label = "lunatic/tfs:editor.program.sample.carry.relay_hop",
        env = { content = "Check in on north wing bulkhead.", channel = "Watchline", source = "Security Officer", pass = 2, mem = { relayed = 1 } },
    },
}

local carry_env_docs: { ProgramEnvDoc } = {
    { name = "content", doc = "lunatic/tfs:editor.program.env.carry.content" },
    { name = "channel", doc = "lunatic/tfs:editor.program.env.carry.channel" },
    { name = "source", doc = "lunatic/tfs:editor.program.env.carry.source" },
    { name = "pass", doc = "lunatic/tfs:editor.program.env.carry.pass" },
    { name = "mem", doc = "lunatic/tfs:editor.program.env.carry.mem" },
}

local programs = {
    slots = {
        controller = { samples = controller_samples, env = controller_env_docs },
        carry = { samples = carry_samples, env = carry_env_docs },
    },
}

return {
    version = 1,
    pack = "lunatic/tfs",
    revision = "18",
    part_families = {
        {
            kind = "structure",
            members = { "apc_no_cell", "apc", "access_point", "apn" },
            slots = {
                power_cell_1 = "lunatic/tfs:editor.prop.power_storage",
                device_link_1 = "lunatic/tfs:editor.prop.network_interface",
            },
            aliases = { lock_access = "access" },
        },
    },
    tools = { "select", "paint", "fill", "erase", "clone", "link", "area" },
    lenses = { "surface", "subfloor", "ceiling", "blend", "device_links" },
    palette_layout = palette_layout,
    prototypes = prototypes,
    composed_tools = composed_tools,
    views = views,
    programs = programs,
    -- A column hinted with a ground role draws as bare rock in the editor.
    ground_roles = { rock = { sprite = "terrain_silicate_rough_flat_1" } },
}
