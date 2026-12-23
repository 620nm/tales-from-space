-- The turbine's pass-completion field and the heartbeat that distinguishes
-- a long, yielding pass from a run whose tasks have stopped.
local turbine = require("@lib/power/turbine")

local turbine_progress = {}

export type PassRecord = {
    compressor: number,
    turbine: number,
    outlet: number,
    progress: number,
}

turbine_progress.RUN = "lunatic/tfs:turbine_run"
turbine_progress.PASS = "lunatic/tfs:turbine_pass"

function turbine_progress.read(rotor: Handle): PassRecord
    local stored = sim.field.get(rotor, turbine_progress.PASS)
    if type(stored) ~= "table" then
        stored = {}
    end
    return {
        compressor = tonumber(stored.compressor) or 0,
        turbine = tonumber(stored.turbine) or 0,
        outlet = tonumber(stored.outlet) or 0,
        progress = tonumber(stored.progress) or 0,
    }
end

function turbine_progress.save(rotor: Handle, record: PassRecord): ()
    sim.field.set({ entity = rotor, key = turbine_progress.PASS, value = record })
end

function turbine_progress.touch(rotor: Handle, run: number, hold_s: number): boolean
    local stored = sim.field.get(rotor, turbine_progress.RUN)
    if type(stored) ~= "table" or stored.active ~= true or tonumber(stored.run) ~= run then
        return false
    end
    local compressor, outlet = turbine.ends(rotor)
    if compressor == nil or outlet == nil then
        return false
    end
    local record = turbine_progress.read(rotor)
    record.progress = sim.tick()
    turbine_progress.save(rotor, record)
    local watts = tonumber(stored.power_w) or 0
    if watts > 0 then
        sim.property.set({
            subject = rotor,
            values = { output_w = watts },
            hold_s = hold_s,
        })
    end
    return true
end

return turbine_progress
