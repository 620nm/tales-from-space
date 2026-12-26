-- Snow blown by a ship is moved, never made or lost. The liner leaves pad B of
-- the shuttle yard and lands there again, and every tile of the map is weighed
-- before and after. Some snow sublimes and leaves through the sky. The whole
-- world's books include that exchange and every retired tile.
local HCN_KG_PER_MOL = 27.025 / 1000 -- content/substances/petrochemicals/hcn.luau
-- Where a snowfall stops, how much a blast may pile up, and the share of that
-- for each tile in under a roof (content/lib/cryo_sky.luau).
local CAP_KG, DRIFT_KG, SHELTER_SHARE = 9, 45, 0.5
local START_KG = 4.5 -- what the ground starts with: 5 L a tile
local WIDTH, HEIGHT, LOWEST, HIGHEST = 56, 100, -1, 3
local GRAM = 0.001
-- ship_flight.ron starts with two empty levels of upper air. Each 3 m³
-- tile carries 200 Pa of HCN (content/blends/cryo_air.luau).
local FLIGHT_HCN_MOL = 29 * 33 * 2 * 3 * 200 / (8.314 * 200)
-- One resting body gives off about 50 W; nothing else here makes heat.
local MOST_WATTS = 100

type Retired = { snow_kg: number, gas_kg: number }
type Books = {
    time_s: number,
    snow_kg: number,
    gas_kg: number,
    deepest_kg: number,
    fallen_kg: number,
    yard: Retired,
    flight: Retired,
    totals: SpecMatterTotals,
}

local ui_controls = require("@helpers/ui_controls")
local timings = t.content_module("shuttles/timings") :: any

t.world_file("shuttle_yard.ron", 0, "free_build")
assert(t.environment().id == "cryo_hydrocarbon")
local pilot = t.join()
t.run_ticks(2)
t.give(pilot, "oxygen_tank")
t.run_ticks(2)
t.use_self(pilot)
t.run_ticks(2)
t.swap_hands(pilot)
t.run_ticks(t.tick_hz() - 6)
assert(assert(t.vitals(pilot)).tank ~= nil, "the pilot is on internals before stepping outside")
t.staff_edit({ Move = { target = t.body_id(pilot), pos = { x = 29, y = 45, z = 0 } } })

local function snow_at(x: number, y: number, z: number): number
    local solid = t.room_solid(x, y, z)
    for key in solid or {} do
        assert(key == "hcn", `{key} lies on ({x}, {y}, {z})`)
    end
    return (if solid then solid.hcn or 0 else 0) * HCN_KG_PER_MOL
end

local function gas_at(x: number, y: number, z: number): number
    local gas = t.room_gas(x, y, z)
    return (if gas then gas.hcn or 0 else 0) * HCN_KG_PER_MOL
end

local function has_part(x: number, y: number, z: number, id: string): boolean
    for _, part in t.composition(x, y, z).components do
        if part.component == id then
            return true
        end
    end
    return false
end

local function weigh(): Books
    local snow_kg, gas_kg, deepest_kg, fallen_kg = 0, 0, 0, 0
    for z = LOWEST, HIGHEST do
        for x = 0, WIDTH - 1 do
            for y = 0, HEIGHT - 1 do
                local kg = snow_at(x, y, z)
                snow_kg += kg
                gas_kg += gas_at(x, y, z)
                deepest_kg = math.max(deepest_kg, kg)
            end
        end
    end
    for _, row in t.ledger_rows("fallout_deposited") do
        local kg, cells = row.kg :: number, row.cells :: number
        assert(row.refused == 0 and math.abs(kg - cells * 0.1) < GRAM, `{kg} kg fell on {cells} tiles`)
        fallen_kg += kg
    end
    local yard = { snow_kg = 0, gas_kg = 0 }
    local flight = { snow_kg = 0, gas_kg = 0 }
    for _, row in t.ledger_rows("turf_retired") do
        local retired = if row.instance == 1 then yard else flight
        for _, matter in (row.impounded or {}) :: { { substance: string, phase: string, moles: number } } do
            if matter.substance == "hcn" then
                local kg = matter.moles * HCN_KG_PER_MOL
                if matter.phase == "solid" then
                    retired.snow_kg += kg
                else
                    assert(matter.phase == "gas", `retired {kg} kg of {matter.phase} HCN`)
                    retired.gas_kg += kg
                end
            end
        end
    end
    assert(assert(t.vitals(pilot)).tank ~= nil, "the pilot stays on internals")
    return {
        time_s = t.now() / t.tick_hz(),
        snow_kg = snow_kg,
        gas_kg = gas_kg,
        yard = yard,
        flight = flight,
        deepest_kg = deepest_kg,
        fallen_kg = fallen_kg,
        totals = t.matter_totals(),
    }
end

local function check_books(before: Books, after: Books, what: string): ()
    -- The world audit credits impounded matter and outgoing vapor and
    -- debits incoming air and fallout. No map is installed within a flight.
    -- The pilot breathes, one mole of oxygen for one of carbon dioxide.
    local was, is = before.totals.substances, after.totals.substances
    local breath = is.o2 + is.co2 - was.o2 - was.co2
    assert(math.abs(breath) < 1e-4, `{what}: {breath} mol of breath`)
    for key, moles in is do
        if key ~= "o2" and key ~= "co2" then
            local off = moles - (was[key] or 0)
            assert(math.abs(off) <= 1e-9 * moles + 1e-9, `{what}: {off} mol of {key} from nowhere`)
        end
    end
    for key in was do
        assert(is[key] ~= nil, `{what}: all of {key} vanished`)
    end
    local heat_j = after.totals.energy_j - before.totals.energy_j
    local most_j = MOST_WATTS * (after.time_s - before.time_s)
    assert(heat_j > -1 and heat_j < most_j, `{what}: {heat_j} J where a body gives off at most {most_j}`)
end

-- The yard is scanned directly. At departure the blank flight map is
-- already live. On return the receipt includes the last of its air.
local function check_flight(before: Books, after: Books, what: string): ()
    check_books(before, after, what)
    local fell = after.fallen_kg - before.fallen_kg
    local retired = after.flight.snow_kg - before.flight.snow_kg
    local air = after.flight.gas_kg - before.flight.gas_kg
    assert(after.yard.snow_kg == before.yard.snow_kg, `{what}: a landing buried snow`)
    local gained = after.snow_kg - before.snow_kg + retired
    air += after.yard.gas_kg - before.yard.gas_kg
    local vapor = after.gas_kg - before.gas_kg + air - FLIGHT_HCN_MOL * HCN_KG_PER_MOL
    local escaped = fell - gained - vapor
    assert(air > 0 and retired > 0, `{what}: flight retired {air} kg vapor and {retired} kg snow`)
    assert(gained > 0 and escaped > 0, `{what}: {fell} kg fell, {gained} stayed solid, {vapor} vapor gain, {escaped} escaped`)
end

local function liner_moves(): number
    local count = 0
    for _, row in t.ledger_rows("region_moved") do
        count += if row.placement == "departures" then 1 else 0
    end
    return count
end

local function fly(moves: number): ()
    t.click(pilot, 29, 44, (assert(t.target_at(pilot, 29, 44, "berth_console"))))
    for _ = 1, 40 * t.tick_hz() do
        if liner_moves() == moves then
            -- A landed ship's old map goes a moment later, with the snow on it.
            t.run_seconds(timings.SHED_SECONDS)
            t.run_ticks(2)
            return
        end
        t.run_ticks(1)
    end
    error(`the liner made {liner_moves()} of {moves} moves`)
end

-- A pavilion beside the pad: a roof from x 37 to 41, y 32 to 42, open on all sides.
for x = 37, 41 do
    for y = 32, 42 do
        assert(t.set_composition(x, y, "plating", 1))
    end
end
-- One tile of it is the tanker's reinforced roof plate.
assert(t.set_composition(39, 37, "hull_plate", 1))

-- Deep enough snow for the blast to matter, and the first landings of the courier
-- and of the tanker.
t.run_seconds(42)
-- The liner's engines, which no roof covers, collect snow on top while it waits.
local engines_kg = 0
for x = 27, 33 do
    for y = 31, 32 do
        engines_kg += snow_at(x, y, 1)
    end
end
assert(engines_kg > 0.1, `snow lies on the engines: {engines_kg} kg`)
local start = weigh()
fly(2)
local away = weigh()
check_flight(start, away, "the takeoff")
assert(away.deepest_kg > 2 * CAP_KG, `the blast piles snow deeper than any fall: {away.deepest_kg} kg`)

assert(away.flight.snow_kg > 0.1, "a flight map went, and its snow with it")

-- The next flight map comes with air of its own, so the books start again.
t.run_seconds(2)
local ready = weigh()
local seeded = ready.totals.substances.hcn - away.totals.substances.hcn
assert(math.abs(seeded - FLIGHT_HCN_MOL) * HCN_KG_PER_MOL < GRAM, `the flight map starts with {seeded} mol HCN`)
fly(4)
local down = weigh()
check_flight(ready, down, "the second flight")
t.run_seconds(1)

-- It snowed on both ships all the while and the blasts blew over them. Their roofs
-- are bare and a row counts them.
local roof = 0
for x = 0, WIDTH - 1 do
    for y = 0, HEIGHT - 1 do
        if has_part(x, y, 1, "titanium_white") then
            roof += 1
            assert(snow_at(x, y, 1) == 0, `snow on the roof at ({x}, {y})`)
        end
    end
end
assert(snow_at(39, 37, 1) == 0 and snow_at(39, 38, 1) > 0.1, "a hull plate sheds too, plating does not")
assert(roof > 80, `both roofs were looked at: {roof} tiles`)
local shed = 0
for _, row in t.ledger_rows("fallout_deposited") :: any do
    shed = math.max(shed, row.shed)
end
assert(shed >= roof, `a batch says the {roof} roof tiles shed it: {shed}`)

-- The blast blows in under the pavilion, less with each tile from its edge. Four
-- tiles in the ground already holds more than may drift there and gains nothing.
assert(down.deepest_kg < DRIFT_KG + GRAM, `a drift stops at {DRIFT_KG} kg: {down.deepest_kg}`)
for x = 37, 41 do
    for y = 32, 42 do
        local steps_in = math.min(x - 36, 42 - x, y - 31, 43 - y)
        local most_kg = math.max(DRIFT_KG * math.pow(SHELTER_SHARE, steps_in), START_KG)
        local kg = snow_at(x, y, 0)
        assert(kg < most_kg + GRAM, `({x}, {y}) is {steps_in} in and holds {kg} of {most_kg} kg`)
    end
end
local inside_kg = snow_at(38, 37, 0)
assert(inside_kg > START_KG + 0.1, `some blew in: {inside_kg} kg`)

-- The hull came down on snow and has none in its cabin.
local cabin = 0
for x = 26, 34 do
    for y = 31, 43 do
        local gas = t.room_gas(x, y)
        if t.exposed(x, y) == false and gas then
            assert(snow_at(x, y, 0) == 0, `no snow aboard at ({x}, {y})`)
            -- The roof also covers the unpressurized engine mounts at
            -- y=31,32. Check the marked cabin floor, including both aisles.
            if has_part(x, y, 0, "floor_tiles") or has_part(x, y, 0, "titanium_blue") then
                cabin += 1
                assert((gas.o2 or 0) > 1, `no breathing supply at ({x}, {y})`)
                assert((gas.hcn or 0) == 0 and (gas.methane or 0) == 0, `outside gas aboard at ({x}, {y})`)
            end
        end
    end
end
assert(cabin == 48, `the cabin was looked at: {cabin} tiles`)

-- A wall a player builds on a snowy roof takes that snow off the map, and a row
-- says how much. Natural ground takes no wall.
t.staff_edit({ Move = { target = t.body_id(pilot), pos = { x = 12, y = 24, z = 1 } } })
t.give(pilot, "metal")
t.run_ticks(2)
ui_controls.build(pilot, "metal", "girder", 12, 25)
t.run_seconds(4.5)
assert(t.ledger_has("StructureStep", "girder", "built"), "the girder rose")
t.click(pilot, 12, 25, (assert(t.target_at(pilot, 12, 25))))
t.run_seconds(3)
local buried, trapped, open_books = 0, 0, weigh()
for _ = 1, 2 * t.tick_hz() do
    local vapor = t.room_gas(12, 25, 1)
    if not vapor then
        break
    end
    buried = snow_at(12, 25, 1)
    trapped = (vapor.hcn or 0) * HCN_KG_PER_MOL
    t.run_ticks(1)
end
assert(buried > 0.05 and t.room_gas(12, 25, 1) == nil, `the wall closed on {buried} kg of snow`)
local walled = weigh()
local rowed = walled.yard.snow_kg - open_books.yard.snow_kg
local gas = walled.yard.gas_kg - open_books.yard.gas_kg
assert(trapped > 0 and math.abs(gas - trapped) < GRAM, `the wall impounded {gas} kg of {trapped} kg vapor`)
assert(math.abs(rowed - buried) < GRAM, `the row names {rowed} kg of the {buried} under the wall`)
local off = (walled.totals.substances.hcn - open_books.totals.substances.hcn) * HCN_KG_PER_MOL
assert(math.abs(off) < GRAM, `the wall changed the global HCN balance by {off} kg`)
assert(#t.ledger_rows("region_move_refused") == 0 and #t.script_errors() == 0)
