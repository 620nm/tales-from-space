-- Research protolathe design catalog: maps each printable design id to its
-- item prototype, category, sprite, label key, print duration, and optional
-- research grant word (`content/lib/research/tuning.luau`).
--
-- Basic Tier 1 stock parts require no grant word (`requires_word == nil`) so a
-- standalone protolathe can always fabricate replacement parts without a core.
-- Tiers 2-4 unlock with `stock_tier2`, `stock_tier3`, and `stock_tier4`.
-- Prototype IDs and sprites match `content/items/electronics/` and
-- `assets/sprites/72-stock-parts.ron`.

local designs = {}

export type DesignCategory = "stock_tier1" | "stock_tier2" | "stock_tier3" | "stock_tier4"

export type DesignSpec = {
    read id: string,
    read item: string,
    read category: DesignCategory,
    read sprite: string,
    read label_key: string,
    read tier: number,
    read print_seconds: number,
    read requires_word: string?,
}

-- Tier print durations in physical seconds: long enough for power loss,
-- cancellation, or walk-away mid-print to register cleanly.
local TIER_1_SECONDS = 3.0
local TIER_2_SECONDS = 4.0
local TIER_3_SECONDS = 5.0
local TIER_4_SECONDS = 6.0

local CATEGORY_ORDER: { DesignCategory } = {
    "stock_tier1",
    "stock_tier2",
    "stock_tier3",
    "stock_tier4",
}
table.freeze(CATEGORY_ORDER)

local CATEGORY_LABEL_KEYS: { [string]: string } = {
    stock_tier1 = "lunatic/tfs:research.lathe.category.stock_tier1",
    stock_tier2 = "lunatic/tfs:research.lathe.category.stock_tier2",
    stock_tier3 = "lunatic/tfs:research.lathe.category.stock_tier3",
    stock_tier4 = "lunatic/tfs:research.lathe.category.stock_tier4",
}
table.freeze(CATEGORY_LABEL_KEYS)

local function make_design(
    item: string,
    category: DesignCategory,
    sprite: string,
    tier: number,
    print_seconds: number,
    requires_word: string?
): DesignSpec
    local spec: DesignSpec = {
        id = item,
        item = item,
        category = category,
        sprite = sprite,
        label_key = "lunatic/tfs:entity." .. item .. ".name",
        tier = tier,
        print_seconds = print_seconds,
        requires_word = requires_word,
    }
    return table.freeze(spec)
end

local LIST: { DesignSpec } = {
    -- Tier 1 basic stock parts (always printable, no research core required).
    make_design("capacitor", "stock_tier1", "capacitor", 1, TIER_1_SECONDS, nil),
    make_design("matter_bin", "stock_tier1", "matter_bin", 1, TIER_1_SECONDS, nil),
    make_design("micro_laser", "stock_tier1", "micro_laser", 1, TIER_1_SECONDS, nil),
    make_design("scanning_module", "stock_tier1", "scan_module", 1, TIER_1_SECONDS, nil),
    make_design("servo", "stock_tier1", "micro_servo", 1, TIER_1_SECONDS, nil),

    -- Tier 2 stock parts (`stock_tier2`).
    make_design("capacitor.tier2", "stock_tier2", "adv_capacitor", 2, TIER_2_SECONDS, "stock_tier2"),
    make_design(
        "matter_bin.tier2",
        "stock_tier2",
        "advanced_matter_bin",
        2,
        TIER_2_SECONDS,
        "stock_tier2"
    ),
    make_design(
        "micro_laser.tier2",
        "stock_tier2",
        "high_micro_laser",
        2,
        TIER_2_SECONDS,
        "stock_tier2"
    ),
    make_design(
        "scanning_module.tier2",
        "stock_tier2",
        "adv_scan_module",
        2,
        TIER_2_SECONDS,
        "stock_tier2"
    ),
    make_design("servo.tier2", "stock_tier2", "nano_servo", 2, TIER_2_SECONDS, "stock_tier2"),

    -- Tier 3 stock parts (`stock_tier3`).
    make_design(
        "capacitor.tier3",
        "stock_tier3",
        "super_capacitor",
        3,
        TIER_3_SECONDS,
        "stock_tier3"
    ),
    make_design(
        "matter_bin.tier3",
        "stock_tier3",
        "super_matter_bin",
        3,
        TIER_3_SECONDS,
        "stock_tier3"
    ),
    make_design(
        "micro_laser.tier3",
        "stock_tier3",
        "ultra_high_micro_laser",
        3,
        TIER_3_SECONDS,
        "stock_tier3"
    ),
    make_design(
        "scanning_module.tier3",
        "stock_tier3",
        "super_scan_module",
        3,
        TIER_3_SECONDS,
        "stock_tier3"
    ),
    make_design("servo.tier3", "stock_tier3", "pico_servo", 3, TIER_3_SECONDS, "stock_tier3"),

    -- Tier 4 stock parts (`stock_tier4`).
    make_design(
        "capacitor.tier4",
        "stock_tier4",
        "quadratic_capacitor",
        4,
        TIER_4_SECONDS,
        "stock_tier4"
    ),
    make_design(
        "matter_bin.tier4",
        "stock_tier4",
        "bluespace_matter_bin",
        4,
        TIER_4_SECONDS,
        "stock_tier4"
    ),
    make_design(
        "micro_laser.tier4",
        "stock_tier4",
        "quadultra_micro_laser",
        4,
        TIER_4_SECONDS,
        "stock_tier4"
    ),
    make_design(
        "scanning_module.tier4",
        "stock_tier4",
        "triphasic_scan_module",
        4,
        TIER_4_SECONDS,
        "stock_tier4"
    ),
    make_design("servo.tier4", "stock_tier4", "femto_servo", 4, TIER_4_SECONDS, "stock_tier4"),
}
table.freeze(LIST)

local ORDER: { string } = {}
local BY_ID: { [string]: DesignSpec } = {}
for _, spec in LIST do
    ORDER[#ORDER + 1] = spec.id
    BY_ID[spec.id] = spec
end
table.freeze(ORDER)
table.freeze(BY_ID)

designs.CATEGORY_ORDER = CATEGORY_ORDER
designs.CATEGORY_LABEL_KEYS = CATEGORY_LABEL_KEYS
designs.LIST = LIST
designs.ORDER = ORDER
designs.BY_ID = BY_ID

function designs.get(design_id: string): DesignSpec?
    return BY_ID[design_id]
end

function designs.is_available(
    spec: DesignSpec,
    unlocked_words: { [string]: boolean }?
): boolean
    local needed = spec.requires_word
    if needed == nil then
        return true
    end
    return unlocked_words ~= nil and unlocked_words[needed] == true
end

function designs.available(unlocked_words: { [string]: boolean }?): { DesignSpec }
    local out: { DesignSpec } = {}
    for _, spec in LIST do
        if designs.is_available(spec, unlocked_words) then
            out[#out + 1] = spec
        end
    end
    return out
end

return table.freeze(designs)
