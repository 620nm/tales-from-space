-- Select the feed and dial together. Each half-second the element pays for
-- reheating the charge before it buys a dose from the dock or inlet.
local inlet = require("@lib/process/inlet")

local pyrolyzer_feed = {}

type Feed = "naphtha" | "tholin_slurry" | "methane"
type FeedRow = {
    substance: Feed,
    phase: "liquid" | "gas",
    cv: number,
    carbon: number,
}
type FoundFeed = { row: FeedRow, from: MatterOwner | Handle, moles: number, temp_k: number }
export type Charge = {
    source: FoundFeed?,
    vessel_read: MatterRead?,
    vessel_iron_mol: number,
    feed: Feed?,
    min_k: number,
    max_k: number,
    target_k: number,
    hot_spot_k: number,
    carbon_mol: number,
    iron_mol: number,
    changed: boolean,
}

local FEED_FIELD = "lunatic/tfs:pyrolyzer_feed"
local TARGET_FIELD = "lunatic/tfs:pyrolyzer_target_k"
local DIAL_FIELDS = table.freeze({ FEED_FIELD, TARGET_FIELD })
local PASS_SECONDS = 0.5
local ELEMENT_W = 3000.0
local CARBON_LIMIT_MOL = 5.0
local MAX_HOT_SPOT_K = 75.0
local SLURRY_MIN_K = 520.0
local NAPHTHA_MIN_K = 1000.0
-- Keep the minimum dose on the hot side of the reaction window even
-- when the holder rounds its energy back to a temperature.
local WINDOW_MARGIN_K = 0.001
local DREGS_MOL = 1e-6
local MAX_DOSE_MOL = 0.25
local FEED_FLOOR_MOL = 1e-4
local BED_IRON_MOL = 0.5
local CATALYST_IRON_MOL = 0.025

-- Heat capacities from the substance registry, J/(mol K), and carbon yield
-- in mol/mol. Select only the named phase, even from a mixed pipe.
local FEEDS: { FeedRow } = {
    { substance = "naphtha", phase = "liquid", cv = 100.0, carbon = 1 },
    { substance = "tholin_slurry", phase = "liquid", cv = 320.0, carbon = 2 },
    { substance = "methane", phase = "gas", cv = 27.4, carbon = 1 },
}
table.freeze(FEEDS)

local function amount_of(read: MatterRead, substance: string, phase: "solid" | "liquid" | "gas"): number
    local entry = read.contents[substance]
    if entry == nil then
        return 0
    end
    if phase == "solid" then
        return entry.solid or 0
    elseif phase == "liquid" then
        return entry.liquid or 0
    end
    return entry.gas or 0
end

local function feed_in(source: MatterOwner | Handle, read: MatterRead?, iron: boolean): FoundFeed?
    if read == nil then
        return nil
    end
    for _, row in FEEDS do
        if iron or row.substance ~= "methane" then
            local moles = amount_of(read, row.substance, row.phase)
            if moles >= FEED_FLOOR_MOL then
                return { row = row, from = source, moles = moles, temp_k = read.temp_k }
            end
        end
    end
    return nil
end

local function find_feed(
    machine: Handle,
    vessel: Handle?,
    vessel_read: MatterRead?,
    reversed: boolean,
    iron: number
): FoundFeed?
    if vessel ~= nil and vessel_read ~= nil then
        local docked = feed_in(vessel, vessel_read, iron >= CATALYST_IRON_MOL)
        if docked ~= nil then
            return docked
        end
    end
    local run = inlet.run(machine, reversed)
    return if run ~= nil then feed_in(run, sim.matter_read(run), iron >= CATALYST_IRON_MOL) else nil
end

-- Iron in the docked vessel becomes the furnace's bed; whether any went in.
local function charge_bed(
    machine: Handle,
    vessel: Handle,
    held: number,
    moles: number
): boolean
    local wanted = BED_IRON_MOL - held
    if wanted <= DREGS_MOL or moles <= DREGS_MOL then
        return false
    end
    return sim.matter.transfer({
        from = vessel,
        to = machine,
        substance = "iron",
        phases = { "solid" },
        amount = if moles < wanted then moles else wanted,
        reason = "charge",
    }) == nil
end

pyrolyzer_feed.FEED_FIELD = FEED_FIELD
pyrolyzer_feed.TARGET_FIELD = TARGET_FIELD
pyrolyzer_feed.PASS_SECONDS = PASS_SECONDS
pyrolyzer_feed.ELEMENT_W = ELEMENT_W
pyrolyzer_feed.CARBON_LIMIT_MOL = CARBON_LIMIT_MOL
pyrolyzer_feed.DREGS_MOL = DREGS_MOL
pyrolyzer_feed.amount_of = amount_of

-- Keep the last dial when the feed runs dry. Resolve again for every user
-- edit so a stale panel cannot push a new feed outside its own range.
function pyrolyzer_feed.select_charge(
    machine: Handle,
    chamber: MatterRead?,
    vessel: Handle?,
    reversed: boolean,
    raw: string?
): Charge
    local carbon = if chamber ~= nil then amount_of(chamber, "carbon", "solid") else 0
    local iron = if chamber ~= nil then amount_of(chamber, "iron", "solid") else 0
    local vessel_read = if vessel ~= nil then sim.matter_read(vessel) else nil
    local vessel_iron_mol = if vessel_read ~= nil
        then amount_of(vessel_read, "iron", "solid")
        else 0
    local source = find_feed(machine, vessel, vessel_read, reversed, iron + vessel_iron_mol)
    local fields = sim.field.read(machine, DIAL_FIELDS)
    local previous = fields[FEED_FIELD] :: Feed?
    local feed = if source ~= nil then source.row.substance else previous
    local slurry = feed == "tholin_slurry"
    local low = if slurry then SLURRY_MIN_K else NAPHTHA_MIN_K
    local high = if slurry then 850 else 1150
    local stored = fields[TARGET_FIELD] :: number?
    local target = if stored ~= nil and stored >= low and stored <= high
        then stored
        elseif slurry then 700
        else 1100
    local typed = if raw ~= nil then tonumber(raw) else nil
    if typed ~= nil and typed == typed then
        target = if typed < low then low elseif typed > high then high else typed
    end
    if feed ~= nil and previous ~= feed then
        sim.field.set({ entity = machine, key = FEED_FIELD, value = feed })
    end
    if target ~= stored and (stored ~= nil or feed ~= nil or typed ~= nil) then
        sim.field.set({ entity = machine, key = TARGET_FIELD, value = target })
    end
    return {
        source = source,
        vessel_read = vessel_read,
        vessel_iron_mol = vessel_iron_mol,
        feed = feed,
        min_k = low,
        max_k = high,
        target_k = target,
        hot_spot_k = if carbon >= CARBON_LIMIT_MOL - DREGS_MOL
            then MAX_HOT_SPOT_K
            else MAX_HOT_SPOT_K * carbon / CARBON_LIMIT_MOL,
        carbon_mol = carbon,
        iron_mol = iron,
        changed = previous ~= feed or (stored ~= nil and target ~= stored),
    }
end

-- Coke halves the usable element power by the cutout. The insulated charge
-- runs hotter too, and the same budget pays for that extra heat.
function pyrolyzer_feed.fire(
    machine: Handle,
    chamber: MatterRead,
    vessel: Handle?,
    charge: Charge
): "heating" | "waiting" | "cracking"
    local light = amount_of(chamber, "naphtha", "liquid")
    local heavy = amount_of(chamber, "tholin_slurry", "liquid")
    local naphtha, slurry = light > DREGS_MOL, heavy > DREGS_MOL
    local target = charge.target_k + charge.hot_spot_k
    -- Finish the previous liquid before switching. Never hold naphtha in
    -- the ash window or mix it with a low-temperature dose.
    if naphtha and target < NAPHTHA_MIN_K then
        target = NAPHTHA_MIN_K
    elseif target < SLURRY_MIN_K + WINDOW_MARGIN_K then
        target = SLURRY_MIN_K + WINDOW_MARGIN_K
    end
    local resistance = 1 + charge.carbon_mol / CARBON_LIMIT_MOL
    local budget_j = ELEMENT_W * PASS_SECONDS / resistance
    local spent_j = 0
    if chamber.moles > DREGS_MOL and chamber.temp_k < target - 1e-6 then
        local short_j = (target - chamber.temp_k) * chamber.heat_capacity_j_per_k
        if short_j >= budget_j then
            sim.matter.add_energy({ owner = machine, joules = budget_j })
            return "heating"
        end
        spent_j = short_j
    end
    if not naphtha and not slurry and vessel ~= nil
        and charge_bed(machine, vessel, charge.iron_mol, charge.vessel_iron_mol)
    then
        return "heating"
    end
    local feed = charge.source
    -- Several hot doses can share a reaction step. Reserve the coke
    -- from all liquid awaiting that step before sizing the next charge.
    local space = CARBON_LIMIT_MOL - charge.carbon_mol - light - 2 * heavy
    if feed ~= nil and space > DREGS_MOL
        and (not naphtha or feed.row.substance == "naphtha")
        and (not slurry or feed.row.substance == "tholin_slurry")
    then
        local limit = MAX_DOSE_MOL / resistance
        local dose = if feed.moles < limit then feed.moles else limit
        local capacity = space / feed.row.carbon
        dose = if capacity < dose then capacity else dose
        local warm_j = (target - feed.temp_k) * feed.row.cv
        if warm_j > 0 then
            local affordable = (budget_j - spent_j) / warm_j
            if affordable < dose then
                dose = affordable
            end
            spent_j += dose * warm_j
        end
        local refused = sim.matter.transfer({
            from = feed.from,
            to = machine,
            substance = feed.row.substance,
            phases = { feed.row.phase },
            amount = dose,
            reason = "feed",
        })
        if refused ~= nil then
            return "waiting"
        end
    end
    if spent_j > 0 then
        sim.matter.add_energy({ owner = machine, joules = spent_j })
    end
    if feed ~= nil or naphtha or slurry then
        return "cracking"
    end
    return if spent_j > 0 then "heating" else "waiting"
end

return pyrolyzer_feed
