-- Snow blown by a ship is moved, never made or lost. The liner leaves pad B of
-- the shuttle yard and lands there again, and every tile of the map is weighed
-- before and after: what the ground, the roofs and the decks gained must be what
-- `fallout_deposited` rows say fell, and the whole world's books must close.
local HCN_KG_PER_MOL = 27.025 / 1000 -- content/substances/petrochemicals/hcn.luau
-- Where a snowfall stops, how much a blast may pile up, and the share of that
-- for each tile in under a roof (content/lib/cryo_sky.luau).
local CAP_KG, DRIFT_KG, SHELTER_SHARE = 9, 45, 0.5
local START_KG = 4.5 -- what the ground starts with: 5 L a tile
local WIDTH, HEIGHT, LOWEST, HIGHEST = 56, 100, -1, 3
local GRAM = 0.001
-- One resting body gives off about 50 W; nothing else here makes heat.
local MOST_WATTS = 100

type Books = { time_s: number, snow_kg: number, deepest_kg: number, fallen_kg: number, totals: SpecMatterTotals }

local ui_controls = require("@helpers/ui_controls")
local timings = t.content_module("shuttles/timings") :: any

t.world_file("shuttle_yard.ron", 0, "free_build")
assert(t.environment().id == "cryo_hydrocarbon")
local pilot = t.join()
t.run_seconds(1)
t.staff_edit({ Move = { target = t.body_id(pilot), pos = { x = 29, y = 45, z = 0 } } })

local function snow_at(x: number, y: number, z: number): number
    local solid, gas = t.room_solid(x, y, z), t.room_gas(x, y, z)
    for key in solid or {} do
        -- Breath freezes too.
        assert(key == "hcn" or key == "co2", `{key} lies on ({x}, {y}, {z})`)
    end
    local moles = (if solid then solid.hcn or 0 else 0) + (if gas then gas.hcn or 0 else 0)
    return moles * HCN_KG_PER_MOL
end

-- Snow that left the world with floor taken away, on the map given or on all others.
local function retired_kg(here: boolean): number
    local kg = 0
    for _, row in t.ledger_rows("turf_retired") :: any do
        for _, matter in (row.impounded or {}) :: { { substance: string, moles: number } } do
            if (row.instance == 1) == here and matter.substance == "hcn" then
                kg += matter.moles * HCN_KG_PER_MOL
            end
        end
    end
    return kg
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
    local snow_kg, deepest_kg, fallen_kg = 0, 0, 0
    for z = LOWEST, HIGHEST do
        for x = 0, WIDTH - 1 do
            for y = 0, HEIGHT - 1 do
                local kg = snow_at(x, y, z)
                snow_kg += kg
                deepest_kg = math.max(deepest_kg, kg)
            end
        end
    end
    for _, row in t.ledger_rows("fallout_deposited") :: any do
        fallen_kg += row.kg
    end
    -- A ship's roof sheds snow. Its engines have none, and what fell on them in
    -- flight goes with the flight map, which each trip uses up.
    fallen_kg -= retired_kg(false)
    return {
        time_s = t.now() / t.tick_hz(),
        snow_kg = snow_kg,
        deepest_kg = deepest_kg,
        fallen_kg = fallen_kg,
        totals = t.matter_totals(),
    }
end

local function check_books(before: Books, after: Books, what: string): ()
    local gained, fell = after.snow_kg - before.snow_kg, after.fallen_kg - before.fallen_kg
    assert(math.abs(gained - fell) < GRAM, `{what}: {fell} kg fell and the map gained {gained}`)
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
    local heat_j = after.totals.energy_j - before.totals.energy_j
    local most_j = MOST_WATTS * (after.time_s - before.time_s)
    assert(heat_j > -1 and heat_j < most_j, `{what}: {heat_j} J where a body gives off at most {most_j}`)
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
check_books(start, away, "the takeoff")
assert(away.deepest_kg > 2 * CAP_KG, `the blast piles snow deeper than any fall: {away.deepest_kg} kg`)

assert(retired_kg(false) > 0.1, "a flight map went, and its snow with it")

-- The next flight map comes with air of its own, so the books start again.
t.run_seconds(2)
local ready = weigh()
fly(4)
local down = weigh()
check_books(ready, down, "the second flight")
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
        if t.exposed(x, y) == false and t.room_gas(x, y) then
            cabin += 1
            assert(snow_at(x, y, 0) == 0, `no snow aboard at ({x}, {y})`)
        end
    end
end
assert(cabin > 20, `the cabin was looked at: {cabin} tiles`)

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
local buried, open_books = 0, weigh()
for _ = 1, 2 * t.tick_hz() do
    if t.room_gas(12, 25, 1) == nil then
        break
    end
    buried = snow_at(12, 25, 1)
    t.run_ticks(1)
end
assert(buried > 0.05 and t.room_gas(12, 25, 1) == nil, `the wall closed on {buried} kg of snow`)
local walled = weigh()
local rowed = retired_kg(true)
assert(math.abs(rowed - buried) < GRAM, `the row names {rowed} kg of the {buried} under the wall`)
local fell, kept = walled.fallen_kg - open_books.fallen_kg, walled.snow_kg - open_books.snow_kg
assert(math.abs(fell - rowed - kept) < GRAM, `{fell} kg fell, {rowed} went under the wall, the map gained {kept}`)
assert(#t.ledger_rows("region_move_refused") == 0 and #t.script_errors() == 0)
