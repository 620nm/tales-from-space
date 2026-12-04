-- Pack-side vessel gauges over the generic `t.vessel_at` spec verb.
local vessel = {}

function vessel.pressure(x: number, y: number, selector: string): number?
    local reading = t.vessel_at(x, y, selector)
    return if reading ~= nil then reading.pressure_kpa else nil
end

function vessel.moles(x: number, y: number, selector: string): { [string]: number }?
    local reading = t.vessel_at(x, y, selector)
    if reading == nil then
        return nil
    end
    local out: { [string]: number } = {}
    for key, row in pairs(reading.contents) do
        local total = (row.solid or 0.0) + (row.liquid or 0.0) + (row.gas or 0.0)
        if total > 0.0 then
            out[key] = total
        end
    end
    return out
end

function vessel.canister_pressure(x: number, y: number): number?
    return vessel.pressure(x, y, "canister")
end

function vessel.tank_pressure(x: number, y: number): number?
    return vessel.pressure(x, y, "stationary_tank")
end

function vessel.tank_moles(x: number, y: number): { [string]: number }?
    return vessel.moles(x, y, "stationary_tank")
end

return vessel
