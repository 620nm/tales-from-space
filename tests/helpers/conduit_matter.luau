-- Pipe-run gauges select retained components on the authored channel.
local conduit_matter = {}

local function instance(x: number, y: number, channel: string?, level: number?): number?
    return t.conduit_instance(x, y, "pipe", channel or "l3", level)
end

function conduit_matter.pressure(x: number, y: number, channel: string?, level: number?): number?
    local id = instance(x, y, channel, level)
    return if id then t.conduit_pressure(x, y, id, level) else nil
end

function conduit_matter.temperature(x: number, y: number, channel: string?, level: number?): number?
    local id = instance(x, y, channel, level)
    return if id then t.conduit_temperature(x, y, id, level) else nil
end

function conduit_matter.energy(x: number, y: number, channel: string?, level: number?): number?
    local id = instance(x, y, channel, level)
    return if id then t.conduit_energy(x, y, id, level) else nil
end

function conduit_matter.gas(x: number, y: number, channel: string?, level: number?): { [string]: number }?
    local id = instance(x, y, channel, level)
    return if id then t.conduit_gas(x, y, id, level) else nil
end

function conduit_matter.liquid(x: number, y: number, channel: string?, level: number?): { [string]: number }?
    local id = instance(x, y, channel, level)
    return if id then t.conduit_liquid(x, y, id, level) else nil
end

function conduit_matter.heat(x: number, y: number, joules: number, channel: string?): boolean
    local id = instance(x, y, channel)
    return if id then t.heat_conduit(x, y, id, joules) else false
end

-- A run's heat capacity, J/K, as dE/dT: a probe of joules in, the rise
-- read before any tick, and the same joules straight back out. E / T is
-- not a capacity, because a mole of a substance with a phase diagram
-- holds cv*T plus its gas row's offset (the engine's
-- docs/matter/registry.md).
local CAPACITY_PROBE_J = 1000.0

function conduit_matter.capacity(x: number, y: number, channel: string?): number
    local before_k = assert(conduit_matter.temperature(x, y, channel))
    assert(conduit_matter.heat(x, y, CAPACITY_PROBE_J, channel), "the probe reaches the run")
    local after_k = assert(conduit_matter.temperature(x, y, channel))
    assert(conduit_matter.heat(x, y, -CAPACITY_PROBE_J, channel), "and leaves it")
    return CAPACITY_PROBE_J / (after_k - before_k)
end

return conduit_matter
