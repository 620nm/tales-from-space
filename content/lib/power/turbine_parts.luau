-- The gas turbine's three installable parts and the ladder each climbs,
-- tg's `/obj/item/turbine_parts` (code/modules/power/turbine/turbine_parts.dm).
-- One socket kind per section; four tiers (TURBINE_PART_TIER_ONE..FOUR,
-- code/__DEFINES/turbine_defines.dm:26-29). `component.efficiency` carries
-- tg's TURBINE_MAX_EFFICIENCY verbatim rather than this pack's stock-part
-- ladder (lib/stock_parts.luau). The rated rpm and temperature each tier
-- carries are said on the part's examine line (`examine`) and are the
-- ratings the running turbine reads (lib/power/gas_turbine_record.luau).
export type PartKind = "compressor" | "rotor" | "stator"

local turbine_parts = {}

turbine_parts.TIERS = 4

-- `get_tier_value(TURBINE_MAX_EFFICIENCY)`: 0.25, then +0.2 a tier
-- (turbine_parts.dm:49-53); the stator's override starts at 0.85 and adds
-- 0.015 (turbine_parts.dm:107-115).
local EFFICIENCY_BASE: { [PartKind]: number } = { compressor = 0.25, rotor = 0.25, stator = 0.85 }
local EFFICIENCY_STEP: { [PartKind]: number } = { compressor = 0.2, rotor = 0.2, stator = 0.015 }

function turbine_parts.efficiency(kind: PartKind, tier: number): number
    return EFFICIENCY_BASE[kind] + EFFICIENCY_STEP[kind] * (tier - 1)
end

local MAX_RPM_BY_TIER: { [number]: number } = {}
local MAX_TEMP_BY_TIER: { [number]: number } = {}
do
    local temp = 50000
    for tier = 1, turbine_parts.TIERS do
        MAX_RPM_BY_TIER[tier] = 50000 * math.pow(2.5, tier - 1)
        if tier > 1 then
            temp = math.pow(temp, 1.2)
        end
        MAX_TEMP_BY_TIER[tier] = temp
    end
end
table.freeze(MAX_RPM_BY_TIER)
table.freeze(MAX_TEMP_BY_TIER)

-- `get_tier_value(TURBINE_MAX_RPM)`: TURBINE_MAX_BASE_RPM (50000,
-- turbine_defines.dm:8), times 2.5 a tier (turbine_parts.dm:37-41).
function turbine_parts.max_rpm(tier: number): number
    local cached = MAX_RPM_BY_TIER[tier]
    if cached ~= nil then
        return cached
    end
    return 50000 * math.pow(2.5, tier - 1)
end

-- `get_tier_value(TURBINE_MAX_TEMP)`: 50000 K, raised to the 1.2th power a
-- tier (turbine_parts.dm:43-47).
function turbine_parts.max_temperature_k(tier: number): number
    local cached = MAX_TEMP_BY_TIER[tier]
    if cached ~= nil then
        return cached
    end
    local value = 50000
    for _ = 2, tier do
        value = math.pow(value, 1.2)
    end
    return value
end

-- What each part is, in the pack's words (tg's descs are
-- turbine_parts.dm:94, :99, :104).
local PURPOSE: { [PartKind]: string } = {
    compressor = "A ring of compressor blades, cut to fit a turbine's intake.",
    rotor = "A balanced turbine shaft, the part a core rotor turns on.",
    stator = "A stator ring that a turbine's exhaust is driven through.",
}

local PLATE_MESSAGE = "lunatic/tfs:items.turbine_part.plate"
local TIER_BY_SUFFIX: { [string]: number } = {
    tier2 = 2,
    tier3 = 3,
    tier4 = 4,
}
table.freeze(TIER_BY_SUFFIX)
local plate_message_defined = false

local function tier_of(subject: Handle): number
    local proto = subject.prototype
    if proto ~= nil then
        local suffix = string.match(proto, "%.([^.]+)$")
        if suffix ~= nil then
            local found = TIER_BY_SUFFIX[suffix]
            if found ~= nil then
                return found
            end
        end
    end
    return 1
end

-- Static examine block describing what the part is (tg's descs are
-- turbine_parts.dm:94, :99, :104). The stamped plate line is appended
-- dynamically via `plate_lines` so its numbers format for the viewer's locale.
function turbine_parts.examine(kind: PartKind): { flavor: string }
    return { flavor = PURPOSE[kind] }
end

-- Register the shared plate examine message once from a roster file.
function turbine_parts.register_plate_message(): ()
    if plate_message_defined then
        return
    end
    plate_message_defined = true
    sim.define("message", PLATE_MESSAGE, { placeholders = { "rpm", "temp" } })
end

-- Append the part's rated rpm and temperature plate line (`turbine_parts.dm:18`).
function turbine_parts.plate_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines: { ExamineLineRow } = {}
    for _, line in ev.lines do
        lines[#lines + 1] = line
    end
    local subject = ev.subject
    if subject ~= nil then
        local tier = tier_of(subject)
        lines[#lines + 1] = {
            key = "turbine_part_plate",
            message = sim.msg(PLATE_MESSAGE, {
                rpm = sim.qty(turbine_parts.max_rpm(tier), "custom", {
                    symbol = "rpm",
                    precision = "integer",
                }),
                temp = sim.qty(turbine_parts.max_temperature_k(tier), "k", {
                    precision = "integer",
                }),
            }),
        }
    end
    return { lines = lines }
end

-- The base item's whole `component` block.
function turbine_parts.base(kind: PartKind): { kind: string, tier: number, efficiency: number }
    return { kind = kind, tier = 1, efficiency = turbine_parts.efficiency(kind, 1) }
end

-- A tier variant's override; `kind` stays the base item's.
function turbine_parts.rung(kind: PartKind, tier: number): { tier: number, efficiency: number }
    return { tier = tier, efficiency = turbine_parts.efficiency(kind, tier) }
end

return turbine_parts
