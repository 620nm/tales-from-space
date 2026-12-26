local disinfection = {}
local illnesses = require("@lib/medical/illnesses")

type Threshold = { agent: string, fraction: number }
type InactivationConfig = {
    valid: boolean,
    contact_seconds: number,
    thresholds: { Threshold },
}
type ContactClock = { since_tick: number, last_tick: number }
type HolderEntry = {
    holder: Handle,
    clocks: { [number]: ContactClock },
    confirmed: boolean,
    initial_missing_sweeps: number,
}
type LiquidSample = { amount_by_name: { [string]: number }, total_ml: number }
type RiderStatus = "missing" | "pending" | "invalid" | "ready"

disinfection.TAG_ID = "lunatic/tfs:contagion_infected"
disinfection.SWEEP_ID = "lunatic/tfs:disinfection"
disinfection.SWEEP_PERIOD_SECONDS = 1
disinfection.SWEEP_PAGE_SIZE = 32
disinfection.SWEEP_MAX_PAGES_PER_TICK = 4

local DEFAULT_ORDER: { string } = {
    "chlorine",
    "bromine",
    "fluorine",
    "iodine",
    "ethanol",
    "space_cleaner",
    "phenol",
}
local DEFAULT_FRACTIONS: { [string]: number } = {
    chlorine = 0.001,
    bromine = 0.001,
    fluorine = 0.001,
    iodine = 0.01,
    ethanol = 0.70,
    space_cleaner = 0.10,
    phenol = 0.05,
}

local configs: { [number]: InactivationConfig } = {}
local entries: { [string]: HolderEntry } = {}
local liquid_names: { string } = {}
local liquid_amounts: { [string]: number } = {}
local liquid_sample: LiquidSample = { amount_by_name = liquid_amounts, total_ml = 0 }
local present_indices: { [number]: boolean } = {}

local function finite_number(value: any): boolean
    return typeof(value) == "number" and value == value and value - value == 0
end

local function valid_index(index: any): boolean
    return finite_number(index) and index >= 0 and index % 1 == 0
end

local function normalize_indices(indices: { number }): { number }?
    local found: { [number]: boolean } = {}
    local result: { number } = {}
    for _, index in indices do
        if not valid_index(index) then
            return nil
        end
        if not found[index] then
            found[index] = true
            result[#result + 1] = index
        end
    end
    table.sort(result)
    return result
end

local function invalid_config(): InactivationConfig
    return {
        valid = false,
        contact_seconds = 10,
        thresholds = {},
    }
end

local function rule_for(index: number): InactivationConfig?
    local cached = configs[index]
    if cached ~= nil then
        return cached
    end

    local definition = illnesses.get(index)
    if definition == nil then
        return nil
    end

    local override: any = definition.inactivation
    local contact_seconds = 10
    if override ~= nil then
        if typeof(override) ~= "table" then
            local invalid = invalid_config()
            configs[index] = invalid
            return invalid
        end
        local configured_contact: any = override.contact_seconds
        if configured_contact ~= nil then
            if not finite_number(configured_contact) or configured_contact <= 0 then
                local invalid = invalid_config()
                configs[index] = invalid
                return invalid
            end
            contact_seconds = configured_contact
        end
    end

    local fractions: any = nil
    if override ~= nil then
        fractions = override.min_fractions
    end

    local thresholds: { Threshold } = {}
    if fractions == nil then
        for _, agent in DEFAULT_ORDER do
            thresholds[#thresholds + 1] = {
                agent = agent,
                fraction = DEFAULT_FRACTIONS[agent],
            }
        end
    else
        if typeof(fractions) ~= "table" then
            local invalid = invalid_config()
            configs[index] = invalid
            return invalid
        end
        local agents: { string } = {}
        for agent, fraction in fractions do
            if typeof(agent) ~= "string"
                or agent == ""
                or typeof(fraction) ~= "number"
                or not finite_number(fraction)
                or fraction <= 0
                or fraction > 1
            then
                local invalid = invalid_config()
                configs[index] = invalid
                return invalid
            end
            agents[#agents + 1] = agent
        end
        table.sort(agents)
        for _, agent in agents do
            thresholds[#thresholds + 1] = {
                agent = agent,
                fraction = fractions[agent],
            }
        end
    end

    local config: InactivationConfig = {
        valid = true,
        contact_seconds = contact_seconds,
        thresholds = thresholds,
    }
    configs[index] = config
    return config
end

local function read_liquid_sample(holder: Handle): LiquidSample?
    table.clear(liquid_names)
    table.clear(liquid_amounts)
    liquid_sample.total_ml = 0

    local matter = sim.matter_read(holder)
    if matter == nil or typeof(matter.contents) ~= "table" then
        return nil
    end

    for name, phases in matter.contents do
        if typeof(name) ~= "string" or typeof(phases) ~= "table" then
            return nil
        end
        liquid_names[#liquid_names + 1] = name
    end
    table.sort(liquid_names)

    local total_ml = 0
    for _, name in liquid_names do
        local phases = matter.contents[name]
        local liquid_ml: any = phases.liquid_ml
        if liquid_ml == nil then
            liquid_ml = 0
        elseif not finite_number(liquid_ml) or liquid_ml < 0 then
            return nil
        end
        liquid_amounts[name] = liquid_ml
        total_ml += liquid_ml
        if not finite_number(total_ml) then
            return nil
        end
    end
    liquid_sample.total_ml = total_ml
    return liquid_sample
end

local function potency(sample: LiquidSample?, config: InactivationConfig): number?
    if sample == nil or sample.total_ml <= 0 then
        return nil
    end
    local total = 0
    for _, threshold in config.thresholds do
        local agent_ml = sample.amount_by_name[threshold.agent] or 0
        total += (agent_ml / sample.total_ml) / threshold.fraction
        if not finite_number(total) then
            return nil
        end
    end
    return total
end

local function entry_for(holder: Handle): HolderEntry
    local key = tostring(holder)
    local existing = entries[key]
    if existing ~= nil and existing.holder == holder then
        return existing
    end
    local created: HolderEntry = {
        holder = holder,
        clocks = {},
        confirmed = false,
        initial_missing_sweeps = 0,
    }
    entries[key] = created
    return created
end

local function retire_holder(holder: Handle): ()
    local key = tostring(holder)
    local existing = entries[key]
    if existing ~= nil and (existing.holder == holder or not existing.holder.alive) then
        entries[key] = nil
    end
    if holder.alive then
        sim.tag.remove({ entity = holder, tag = disinfection.TAG_ID })
    end
end

local function read_rider(holder: Handle): (RiderStatus, { number }?)
    local rows = sim.riders(holder)
    if rows == nil then
        return "missing", nil
    end

    local found: RiderEntry? = nil
    for _, row in rows do
        if row.id == "contagion" then
            if found ~= nil then
                return "invalid", nil
            end
            found = row
        end
    end
    if found == nil then
        return "missing", nil
    end
    if found.pending == true then
        return "pending", nil
    end

    local raw: any = found.fields.illnesses
    if typeof(raw) ~= "table" then
        return "invalid", nil
    end
    local indices: { number } = {}
    for key, index in raw do
        if typeof(key) ~= "number"
            or key < 1
            or key % 1 ~= 0
            or typeof(index) ~= "number"
            or not valid_index(index)
        then
            return "invalid", nil
        end
        indices[#indices + 1] = index
    end
    if #raw ~= #indices then
        return "invalid", nil
    end
    table.sort(indices)
    local write_index = 1
    for read_index = 1, #indices do
        local index = indices[read_index]
        if read_index == 1 or index ~= indices[read_index - 1] then
            indices[write_index] = index
            write_index += 1
        end
    end
    for index = write_index, #indices do
        indices[index] = nil
    end
    return "ready", indices
end

local function reset_clocks(entry: HolderEntry): ()
    entry.clocks = {}
end

local function prune_clocks(entry: HolderEntry, indices: { number }): ()
    table.clear(present_indices)
    for _, index in indices do
        present_indices[index] = true
    end
    for index in entry.clocks do
        if not present_indices[index] then
            entry.clocks[index] = nil
        end
    end
end

local function max_sample_gap_ticks(one_second_ticks: number): number
    local pass_seconds = disinfection.SWEEP_PERIOD_SECONDS
    local stats = sim.sweep.stats({ id = disinfection.SWEEP_ID })
    if stats ~= nil and stats.last_visited > 0 then
        local pages = (stats.last_visited + disinfection.SWEEP_PAGE_SIZE - 1)
            // disinfection.SWEEP_PAGE_SIZE
        local pages_per_second = disinfection.SWEEP_MAX_PAGES_PER_TICK * one_second_ticks
        if pages_per_second > 0 then
            local needed_seconds = (pages + pages_per_second - 1) // pages_per_second
            if needed_seconds > pass_seconds then
                pass_seconds = needed_seconds
            end
        end
    end
    return (pass_seconds + disinfection.SWEEP_PERIOD_SECONDS) * one_second_ticks + 1
end

local function observe(
    entry: HolderEntry,
    indices: { number },
    tick: number,
    sample: LiquidSample?,
    one_second_ticks: number,
    maximum_sample_gap_ticks: number?
): { number }
    prune_clocks(entry, indices)

    local cured: { number } = {}
    if not finite_number(tick)
        or tick < 0
        or tick % 1 ~= 0
        or not finite_number(one_second_ticks)
        or one_second_ticks < 1
    then
        reset_clocks(entry)
        return cured
    end
    local gap_limit = maximum_sample_gap_ticks or max_sample_gap_ticks(one_second_ticks)

    for _, index in indices do
        local config = rule_for(index)
        local current_potency: number? = nil
        if config ~= nil and config.valid then
            current_potency = potency(sample, config)
        end
        if config == nil or not config.valid or current_potency == nil or current_potency < 1 then
            entry.clocks[index] = nil
        else
            local clock = entry.clocks[index]
            if clock == nil
                or tick < clock.last_tick
                or tick - clock.last_tick > gap_limit
            then
                clock = { since_tick = tick, last_tick = tick }
                entry.clocks[index] = clock
            else
                clock.last_tick = tick
            end

            local elapsed_seconds = sim.seconds(tick - clock.since_tick)
            if finite_number(elapsed_seconds) and elapsed_seconds >= config.contact_seconds then
                cured[#cured + 1] = index
                entry.clocks[index] = nil
            end
        end
    end
    return cured
end

local function apply_cures(
    holder: Handle,
    indices: { number },
    cured: { number }
): ()
    if #cured == 0 or not holder.alive then
        return
    end
    local removed: { [number]: boolean } = {}
    for _, index in cured do
        removed[index] = true
    end
    local remaining: { number } = {}
    for _, index in indices do
        if not removed[index] then
            remaining[#remaining + 1] = index
        end
    end

    if #remaining == 0 then
        sim.rider.clear({ owner = holder, rider = "contagion" })
        return
    end

    sim.rider.set({ owner = holder, rider = "contagion", fields = { illnesses = remaining } })
end

local function sample_entry(
    entry: HolderEntry,
    holder: Handle,
    indices: { number },
    tick: number,
    one_second_ticks: number,
    maximum_sample_gap_ticks: number?
): ()
    local sample = read_liquid_sample(holder)
    local cured = observe(entry, indices, tick, sample, one_second_ticks, maximum_sample_gap_ticks)
    apply_cures(holder, indices, cured)
end

function disinfection.arrived(holder: Handle, indices: { number }): ()
    if not holder.alive then
        return
    end
    local normalized = normalize_indices(indices)
    if normalized == nil then
        local existing = entries[tostring(holder)]
        if existing ~= nil and existing.holder == holder then
            reset_clocks(existing)
        end
        return
    end
    if #normalized == 0 then
        return
    end
    local entry = entry_for(holder)
    entry.initial_missing_sweeps = 0
    sim.tag.add({ entity = holder, tag = disinfection.TAG_ID })
    sample_entry(entry, holder, normalized, sim.tick(), sim.ticks(1), nil)
end

function disinfection.cleared(holder: Handle): ()
    retire_holder(holder)
end

function disinfection.on_sweep_page(ev: SweepPagePayload): ()
    if ev.sweep ~= disinfection.SWEEP_ID then
        return
    end
    local tick = sim.tick()
    local one_second_ticks = sim.ticks(1)
    local gap_limit: number? = if finite_number(one_second_ticks) and one_second_ticks >= 1
        then max_sample_gap_ticks(one_second_ticks)
        else nil
    for _, holder in ev.entities do
        if not holder.alive then
            local key = tostring(holder)
            local existing = entries[key]
            if existing ~= nil and existing.holder == holder then
                entries[key] = nil
            end
        else
            local entry = entry_for(holder)
            local status, indices = read_rider(holder)
            if status == "ready" then
                if indices == nil or #indices == 0 then
                    retire_holder(holder)
                else
                    entry.confirmed = true
                    entry.initial_missing_sweeps = 0
                    sample_entry(entry, holder, indices, tick, one_second_ticks, gap_limit)
                end
            elseif status == "missing" then
                if entry.confirmed then
                    retire_holder(holder)
                else
                    entry.initial_missing_sweeps += 1
                    if entry.initial_missing_sweeps > 1 then
                        retire_holder(holder)
                    end
                end
            elseif status == "invalid" then
                reset_clocks(entry)
            end
        end
    end
end

function disinfection.reset(): ()
    entries = {}
end

return disinfection
