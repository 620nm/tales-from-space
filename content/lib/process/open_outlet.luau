-- Where a process machine's gas goes with no pipe on its outlet: back into a
-- sealed docked vessel, up to what that will hold, or else into the room. With
-- a pipe the prototype's own `relief` row does this work.
local open_outlet = {}

-- What the gas goes into, as it stood when read.
export type Sink = { owner: MatterOwner | Handle, read: MatterRead }

local R_J_PER_MOL_K = 8.314462618
-- A vessel with a pressure rating is filled to this share of it, and one with
-- none, a corked bottle, to about what holds in a fizzy drink.
local RATED_SHARE = 0.8
local UNRATED_KPA = 600
local LEAST_MOL = 1e-6
local GAS: { "solid" | "liquid" | "gas" | "suspended" } = { "gas" }

-- The machine's sink; nil only where there is neither vessel nor tile.
function open_outlet.sink(machine: Handle, vessel: Handle?): Sink?
    if vessel ~= nil and vessel.alive then
        local held = sim.matter_read(vessel)
        if held ~= nil and held.sealed then
            return { owner = vessel, read = held }
        end
    end
    local at = machine.tile
    local room = if at ~= nil then sim.matter_read(at.matter) else nil
    return if at ~= nil and room ~= nil then { owner = at.matter, read = room } else nil
end

-- The pressure a machine that stops at `stop_kpa` may fill this sink to.
local function ceiling_kpa(sink: Sink, stop_kpa: number): number
    if not sink.read.sealed then
        return stop_kpa
    end
    local integrity = sink.read.integrity
    local rated = if integrity ~= nil then integrity.strain_kpa else nil
    return math.min(stop_kpa, if rated ~= nil then rated * RATED_SHARE else UNRATED_KPA)
end

-- Whether the sink takes no more.
function open_outlet.is_full(sink: Sink?, stop_kpa: number): boolean
    return sink == nil or sink.read.pressure_kpa >= ceiling_kpa(sink, stop_kpa)
end

-- Lets gas out of the machine's own holder, `own`, until the two sides level or
-- the sink is full, and never back. `cool_to_k` gives the gas's heat over that
-- temperature to the room on its way into a vessel.
function open_outlet.vent(machine: Handle, own: MatterRead, sink: Sink?, stop_kpa: number, cool_to_k: number?): ()
    if sink == nil or own.headspace_l <= 0 or sink.read.headspace_l <= 0 then
        return
    end
    local gas = 0
    for _, entry in own.contents do
        gas += entry.gas or 0
    end
    local over_kpa = own.pressure_kpa - sink.read.pressure_kpa
    local room_kpa = ceiling_kpa(sink, stop_kpa) - sink.read.pressure_kpa
    -- One kPa in one liter is one joule.
    local rt = R_J_PER_MOL_K * own.temp_k
    local moles = math.min(
        gas,
        over_kpa / (rt * (1 / own.headspace_l + 1 / sink.read.headspace_l)),
        room_kpa * sink.read.headspace_l / rt
    )
    if moles <= LEAST_MOL then
        return
    end
    if
        sim.matter.transfer({
            from = machine,
            to = sink.owner,
            amount = moles,
            phases = GAS,
            reason = "vent",
        }) ~= nil
    then
        return
    end
    local at = machine.tile
    if cool_to_k ~= nil and own.temp_k > cool_to_k and sink.read.sealed and at ~= nil then
        local heat_j = moles / gas * own.gas_heat_capacity_j_per_k * (own.temp_k - cool_to_k)
        sim.matter.add_energy({ owner = sink.owner, joules = -heat_j })
        sim.matter.add_energy({ owner = at.matter, joules = heat_j })
    end
end

return open_outlet
