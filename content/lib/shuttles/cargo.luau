-- The tanker carries oil in one sealed hold. Each pump stroke settles on its own receipt.
local cargo = {}

cargo.CAPACITY_L = 1000 -- structures/shuttle/shuttle_hold.luau
local L_PER_MOL = 0.25 -- 200 g/mol at 0.80 g/mL, substances/petrochemicals/crude_oil.luau
local STROKE_MOL = 1000 -- Four strokes per load.
local MOLAR_EPSILON = 1e-9 -- Engine transfer floor, lunatic-matter/src/units.rs
cargo.EPSILON_L = MOLAR_EPSILON * L_PER_MOL

local function fixed(thing: Handle, prototype: string): boolean
    return thing.alive and thing.prototype == prototype and thing.anchored
end

-- The shore coupling meets the forward flange of a live hold.
local function coupled(hold: Handle, tank: Handle): boolean
    if not fixed(tank, "stationary_tank") then
        return false
    end
    local ship, shore = hold.tile, tank.tile
    return ship ~= nil
        and shore ~= nil
        and ship.instance == shore.instance
        and ship.z == shore.z
        and math.abs(ship.x - shore.x) + math.abs(ship.y - shore.y) == 1
end

local function intact(read: MatterRead): boolean
    local shell = read.integrity
    return read.sealed and (shell == nil or not (shell.broken or shell.leaking))
end

local function crude_mol(read: MatterRead): number
    local oil = read.contents.crude_oil
    return if oil == nil then 0 else oil.liquid or 0
end

local function token(loading: boolean, serial: number): string
    return (if loading then "shuttle_load:" else "shuttle_unload:") .. serial
end

-- Zero is a clear hold. An invalid vessel or any other substance or phase reads nil.
function cargo.liters(hold: Handle): number?
    if not fixed(hold, "shuttle_hold") then
        return nil
    end
    local flags = sim.property.read(hold)
    if flags == nil then
        return nil
    end
    local unlimited, valve = flags.unlimited, flags.valve_open
    if
        type(unlimited) ~= "table"
        or unlimited.value ~= false
        or type(valve) ~= "table"
        or valve.value ~= false
    then
        return nil
    end
    local read = sim.matter_read(hold)
    if read == nil or read.volume_l ~= cargo.CAPACITY_L or not intact(read) then
        return nil
    end
    local oil = crude_mol(read)
    if oil ~= read.moles or oil * L_PER_MOL > cargo.CAPACITY_L then
        return nil
    end
    return oil * L_PER_MOL
end

function cargo.full(hold: Handle): boolean
    local liters = cargo.liters(hold)
    return liters ~= nil and cargo.CAPACITY_L - liters <= cargo.EPSILON_L
end

function cargo.empty(hold: Handle): boolean
    return cargo.liters(hold) == 0
end

-- True queues one transfer. The controller supplies a fresh serial for each stroke.
function cargo.pump(hold: Handle, tank: Handle, loading: boolean, serial: number): boolean
    local liters = cargo.liters(hold)
    if liters == nil or not coupled(hold, tank) then
        return false
    end
    local shore = sim.matter_read(tank)
    if shore == nil or not intact(shore) then
        return false
    end
    local available = if loading then crude_mol(shore) else liters / L_PER_MOL
    local room_l = if loading then cargo.CAPACITY_L - liters else shore.headspace_l
    local room_mol = room_l / L_PER_MOL
    local amount = if available < room_mol then available else room_mol
    if amount <= MOLAR_EPSILON then
        return false
    end
    return sim.matter.transfer({
        from = if loading then tank else hold,
        to = if loading then hold else tank,
        amount = if amount > STROKE_MOL then STROKE_MOL else amount,
        substance = "crude_oil",
        phases = { "liquid" },
        overflow = "restore",
        reason = if loading then "shuttle_load" else "shuttle_unload",
        token = token(loading, serial),
    }) == nil
end

-- Ignore unrelated transfers. A failed stroke settles at zero, a partial one at its actual liters.
function cargo.receipt(
    ev: MatterTransferDonePayload,
    hold: Handle,
    tank: Handle,
    loading: boolean,
    serial: number
): number?
    if ev.token ~= token(loading, serial) then
        return nil
    end
    local from = if loading then tank else hold
    local to = if loading then hold else tank
    if (ev.from ~= nil and ev.from ~= from) or (ev.to ~= nil and ev.to ~= to) then
        return nil
    end
    if
        ev.result ~= "done"
        or ev.from == nil
        or ev.to == nil
        or ev.spilled ~= 0
        or ev.moved <= 0
        or ev.moved > STROKE_MOL + MOLAR_EPSILON
        or not fixed(hold, "shuttle_hold")
        or not coupled(hold, tank)
    then
        return 0
    end
    return ev.moved * L_PER_MOL
end

return table.freeze(cargo)
