-- Snow blown by a ship is moved, never made or lost. The liner leaves pad B of
-- the shuttle yard and lands there again, and every tile of the map is weighed
-- before and after: what the ground, the roofs and the decks gained must be what
-- `fallout_deposited` rows say fell, and the whole world's books must close.
local HCN_KG_PER_MOL = 27.025 / 1000 -- content/substances/petrochemicals/hcn.luau
local CAP_KG = 9 -- where a snowfall stops (content/environments/cryo_hydrocarbon.luau)
local WIDTH, HEIGHT, LOWEST, HIGHEST = 32, 62, -1, 3
local GRAM = 0.001
-- One batch of snow on one tile, and the liner's heaters and engines, which no
-- roof covers.
local BATCH_KG = 0.1
local ENGINE_TOPS = 12
-- One resting body gives off about 50 W; nothing else here makes heat.
local MOST_WATTS = 100

type Books = { time_s: number, snow_kg: number, deepest_kg: number, fallen_kg: number, totals: SpecMatterTotals }

local ui_controls = require("@helpers/ui_controls")

t.world_file("shuttle_yard.ron", 0, "free_build")
assert(t.environment().id == "cryo_hydrocarbon")
local pilot = t.join()
t.run_seconds(1)
t.staff_edit({ Move = { target = t.body_id(pilot), pos = { x = 21, y = 28, z = 0 } } })

local function snow_at(x: number, y: number, z: number): number
    local solid, gas = t.room_solid(x, y, z), t.room_gas(x, y, z)
    for key in solid or {} do
        -- Breath freezes too.
        assert(key == "hcn" or key == "co2", `{key} lies on ({x}, {y}, {z})`)
    end
    local moles = (if solid then solid.hcn or 0 else 0) + (if gas then gas.hcn or 0 else 0)
    return moles * HCN_KG_PER_MOL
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
        if row.instance ~= 1 then
            -- It fell on a ship in flight, on a map of its own, and comes down
            -- with the roof. What lies on the engines stays behind up there:
            -- the air above them is not the ship's.
            fallen_kg -= ENGINE_TOPS * BATCH_KG
        end
    end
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
    t.click(pilot, 21, 29, (assert(t.target_at(pilot, 21, 29, "berth_console"))))
    for _ = 1, 40 * t.tick_hz() do
        if liner_moves() == moves then
            return
        end
        t.run_ticks(1)
    end
    error(`the liner made {liner_moves()} of {moves} moves`)
end

-- Deep enough snow for the blast to matter, and the courier's own landing.
t.run_seconds(28)
local start = weigh()
fly(2)
local away = weigh()
check_books(start, away, "the takeoff")
assert(away.deepest_kg > 2 * CAP_KG, `the blast piles snow deeper than any fall: {away.deepest_kg} kg`)

t.run_seconds(2)
fly(4)
t.run_seconds(1)
local down = weigh()
check_books(away, down, "the landing")
-- The hull came down on snow and has none in its cabin.
local cabin = 0
for x = 16, 24 do
    for y = 30, 42 do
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
local rowed = 0
for _, row in t.ledger_rows("turf_retired") do
    for _, matter in (row.impounded or {}) :: { { substance: string, moles: number } } do
        rowed += if matter.substance == "hcn" then matter.moles * HCN_KG_PER_MOL else 0
    end
end
assert(math.abs(rowed - buried) < GRAM, `the row names {rowed} kg of the {buried} under the wall`)
local fell, kept = walled.fallen_kg - open_books.fallen_kg, walled.snow_kg - open_books.snow_kg
assert(math.abs(fell - rowed - kept) < GRAM, `{fell} kg fell, {rowed} went under the wall, the map gained {kept}`)
assert(#t.ledger_rows("region_move_refused") == 0 and #t.script_errors() == 0)
