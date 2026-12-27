-- Carved columns 3-6 fill a whole outdoor cell below the ice bank at level 0.
-- At (8, 1) a second pool stands 1.5 m deep under the upper air.
-- Both retain their 200 K tholin slurry over ten minutes.
-- A separate dry cut at (11, 1) exposes the lower air without sea headspace.
t.world(
    [==[(
    name: "tholin slurry sea",
    needs: ["gravity"],
    levels_below_ground: 1,
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: {
        'o': (composition: ()),
        's': (composition: (substrate: Named("ground"), material: Named("hydrocarbon_sea"))),
    },
    ground: (
        legend: {
            'w': (liquid: Some("hydrocarbon_sea")),
            '#': (height: 1, material: Some(Blend("ice_bedrock"))),
            'd': (height: -1),
        },
        rows: ["...wwww###...", "...wwww#.#.d.", "...wwww###..."],
    ),
    levels: [
        (rows: ["ooooooooooooo", "ooooooooooooo", "ooooooooooooo"]),
        (
            rows: ["ooooooooooooo", "oooooooosoooo", "ooooooooooooo"],
            structures: [(2, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)
assert(t.environment().id == "cryo_hydrocarbon", "a 200 K map rolls the cryo-hydrocarbon world")

type SeaCell = { x: number, y: number, slurry_l: number }

local SURFACE_K = 200.0 -- content/environments/cryo_hydrocarbon.luau
local SHORE_LEVEL = 0
local BASIN_LEVEL = -1
local FIRST_SEA_X = 3
local LAST_SEA_X = 6
local BEACH_X = FIRST_SEA_X - 1
local STROKE_X = FIRST_SEA_X + 1
local MID_ROW = 1
local FILL_TOLERANCE_L = 1
-- Liquid properties from the tholin_slurry substance.
local SLURRY_G_PER_MOL = 239.41
local SLURRY_G_PER_ML = 1.05

local tile = t.tile()
if tile == nil then
    error("the sea requires physical tile geometry")
end
local CELL_L = tile.cell_volume_m3 * 1000

local function room_liquid(x: number, y: number, level: number): { [string]: number }
    local liquid = t.room_liquid(x, y, level)
    if liquid == nil then
        error("no matter cell at (" .. x .. ", " .. y .. ", " .. level .. ")")
    end
    return liquid
end

local function dry_cell(x: number, y: number, level: number, where: string): ()
    local wet_l = 0
    for _, liters in room_liquid(x, y, level) do
        wet_l += liters
    end
    assert(wet_l < 1e-3, `expected dry ground {where}, got {wet_l} L`)
end

local function sample_sea(x: number, y: number, level: number, expected_l: number, when: string): SeaCell
    local where = `{when} ({x}, {y}, {level})`
    local liquid = room_liquid(x, y, level)
    local slurry_l = liquid.tholin_slurry or 0
    assert(
        math.abs(slurry_l - expected_l) < FILL_TOLERANCE_L,
        `sea volume {where}: {slurry_l} L against {expected_l} L`
    )
    for id, liters in liquid do
        assert(id == "tholin_slurry" or liters == 0, `unexpected liquid {where}: {id} {liters} L`)
    end
    local kelvin = assert(t.room_temperature(x, y, level), `no temperature {where}`)
    assert(math.abs(kelvin - SURFACE_K) < 0.1, `sea temperature {where}: {kelvin} K`)
    return { x = x, y = y, slurry_l = slurry_l }
end

local function sea_stands(when: string): { SeaCell }
    local cells: { SeaCell } = {}
    for y = 0, 2 do
        for x = 0, LAST_SEA_X do
            local where = when .. " (" .. x .. ", " .. y .. ")"
            dry_cell(x, y, SHORE_LEVEL, where)
            if x < FIRST_SEA_X then
                assert(t.room_liquid(x, y, BASIN_LEVEL) == nil, "solid ice under bank " .. where)
                continue
            end

            cells[#cells + 1] = sample_sea(x, y, BASIN_LEVEL, CELL_L, when)
        end
    end
    cells[#cells + 1] = sample_sea(8, 1, SHORE_LEVEL, 1500, when)
    local headspace = assert(t.room_gas(8, 1, SHORE_LEVEL), "the surface pool has air above it")
    assert((headspace.n2 or 0) > 1 and (headspace.methane or 0) > 1, "upper air occupies the remaining volume")
    return cells
end

local function expect_methane_kpa(x: number, y: number, level: number, expected_kpa: number): ()
    local where = `({x}, {y}, {level})`
    local gas = t.room_gas(x, y, level)
    if gas == nil then
        error(`no air at {where}`)
    end
    local gas_moles = 0
    for _, moles in gas do
        gas_moles += moles
    end
    assert(gas_moles > 0, `air at {where} has gas`)
    local pressure_kpa = assert(t.room_pressure(x, y, level), `no pressure at {where}`)
    local methane_kpa = pressure_kpa * (gas.methane or 0) / gas_moles
    assert(math.abs(methane_kpa - expected_kpa) < 0.25, `methane at {where}: {methane_kpa} kPa vs {expected_kpa} kPa`)
end

local function column_liquid_l(x: number, y: number): number
    local cell = room_liquid(x, y, BASIN_LEVEL)
    return cell.tholin_slurry or 0
end

local function basin_liquid_l(): number
    local liters = 0
    for y = 0, 2 do
        for x = FIRST_SEA_X, LAST_SEA_X do
            liters += column_liquid_l(x, y)
        end
    end
    return liters
end

local function sea_processed(): boolean
    local processed = t.room_processed(STROKE_X, MID_ROW, BASIN_LEVEL)
    if processed == nil then
        error("no unambiguous matter step for the lower sea cell")
    end
    return processed
end

t.run_ticks(4)
local initial = sea_stands("at once")
t.run_seconds(600)
for index, cell in sea_stands("ten minutes on") do
    local before = initial[index]
    local where = " at (" .. cell.x .. ", " .. cell.y .. ")"
    local change_l = cell.slurry_l - before.slurry_l
    assert(math.abs(change_l) < FILL_TOLERANCE_L, "slurry drift" .. where .. ": " .. change_l .. " L")
end

-- Snow reaches the sea, where the full columns exceed the condensed depth cap.
local carved_columns = (LAST_SEA_X - FIRST_SEA_X + 1) * 3
local batches = t.ledger_rows("fallout_deposited")
assert(#batches == 60, `ten minutes of snow, got {#batches} batches`)
for _, batch in batches do
    assert(batch.capped == carved_columns, "only the carved columns are capped")
    assert(batch.refused == 0, "no snow is refused")
end
local shore = assert(t.room_solid(BEACH_X, MID_ROW, SHORE_LEVEL))
assert((shore.hcn or 0) > 0, "HCN snow settles on the bank")

-- The standing pool and the dry cut retain the air of their respective layers.
local upper_methane_kpa = 7.5 -- content/blends/cryo_air.luau
local lowland_methane_kpa = 15 -- content/blends/cryo_low_air.luau
expect_methane_kpa(8, MID_ROW, SHORE_LEVEL, upper_methane_kpa)
dry_cell(11, MID_ROW, BASIN_LEVEL, "at the lowland air sample")
local pocket_kpa = assert(t.room_pressure(11, MID_ROW, BASIN_LEVEL), "the lowland pocket has pressure")
local pocket_k = assert(t.room_temperature(11, MID_ROW, BASIN_LEVEL), "the lowland pocket has a temperature")
assert(math.abs(pocket_kpa - 150) < 0.5, `lowland air stays near 150 kPa, got {pocket_kpa} kPa`)
assert(math.abs(pocket_k - SURFACE_K) < 0.1, `lowland air stays near {SURFACE_K} K, got {pocket_k} K`)
expect_methane_kpa(11, MID_ROW, BASIN_LEVEL, lowland_methane_kpa)
expect_methane_kpa(11, MID_ROW, SHORE_LEVEL, upper_methane_kpa)

-- Quiet for a whole fallout interval before anyone warm comes near: a stable
-- fill alone cannot show whether the sea slept.
local hz = t.tick_hz()
local quiet_required = 10 * hz
for step = 1, quiet_required do
    t.tick()
    assert(not sea_processed(), `lower sea processed with nobody there on sample {step}`)
end

t.set_round_flag("lunatic/tfs:breathing", false)
local player = t.join()
t.tick()
t.move(player, "east")
t.run_seconds(3)
local falls = t.ledger_rows("level_changed")
assert(#falls == 1 and falls[1].via == "fall" and falls[1].levels == 1, "one fall from the beach into the basin")
local fell_from = assert(falls[1].pos)
local fell_to = falls[1].to
assert(type(fell_to) == "table", "the fall names its destination")
assert(fell_from[3] == SHORE_LEVEL and (fell_to :: { number })[3] == BASIN_LEVEL, "the fall crosses into level -1")
assert(#t.ledger_rows("physical_motion_landed") == 1, "the player lands on the seabed")
local player_x, player_y = t.pos(player)
assert(player_x == FIRST_SEA_X and player_y == MID_ROW, "the player reaches the first sea column")

assert(#t.seen_matter(player, STROKE_X, MID_ROW) == 0, "the diver cannot see the next sea column")
assert(#t.seen_ground(player, FIRST_SEA_X, MID_ROW) == 0, "even the bottom underfoot is hidden")

-- An inlet shallow enough to work in has the same liquid, with the worker's
-- head above the surface. A mop can reach a neighboring column here.
t.world(
    [==[(
    name: "shallow tholin inlet",
    needs: ["gravity"],
    levels_below_ground: 1,
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: {
        'o': (composition: ()),
        's': (composition: (substrate: Named("ground"), material: Named("hydrocarbon_sea"))),
    },
    ground: (legend: { 'd': (height: -1) }, rows: ["...dddd", "...dddd", "...dddd"]),
    levels: [
        (rows: ["ooossss", "ooossss", "ooossss"]),
        (
            rows: ["ooooooo", "ooooooo", "ooooooo"],
            structures: [(2, 1, "player_spawn")],
            items: [(2, 1, "mop")],
        ),
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(12)
assert(not sea_processed(), "the shallow sea sleeps before the stroke")
sample_sea(STROKE_X, MID_ROW, BASIN_LEVEL, 1500, "before entering")
player = t.join()
t.tick()
local mop = assert(t.target_at(player, BEACH_X, MID_ROW, "mop"))
t.click(player, BEACH_X, MID_ROW, mop)
t.tick()
assert(t.hands(player).held == "mop", "the player picks up the empty mop on the beach")
local empty = assert(t.contents(mop))
assert((empty.tholin_slurry or 0) == 0, "the mop starts without sea liquid")

t.move(player, "east")
t.run_seconds(3)
assert(#t.seen_matter(player, STROKE_X, MID_ROW) > 0, "the surface is visible while wading")
local before_l = basin_liquid_l()
local column_before_l = column_liquid_l(STROKE_X, MID_ROW)
t.click_turf(player, STROKE_X, MID_ROW)
local woke = false
local slurry_mol = 0
for _ = 1, 3 * hz do
    t.tick()
    local processed = sea_processed()
    local contents = assert(t.contents(mop))
    slurry_mol = contents.tholin_slurry or 0
    if slurry_mol > 0 then
        woke = processed
        break
    end
end
local lifted_g = slurry_mol * SLURRY_G_PER_MOL
local lifted_l = lifted_g / SLURRY_G_PER_ML / 1000
assert(math.abs(lifted_l - 0.25) < 1e-3, `a full mop head lifts a quarter liter, got {lifted_l} L`)
assert(math.abs(lifted_g - 262.5) < 1, `the mop holds 262.5 g of slurry, got {lifted_g} g`)

-- Neighboring columns can level out. Measure the whole finite basin.
local lost_l = before_l - basin_liquid_l()
assert(math.abs(lost_l - lifted_l) < 1e-3, `the sea lost {lost_l} L vs {lifted_l} L held`)
local column_loss_l = column_before_l - column_liquid_l(STROKE_X, MID_ROW)
assert(math.abs(column_loss_l - lifted_l) < 1e-3, "the stroke draws from the selected lower column")
-- A wet head in hand vents into the neighboring cell. Stow it before
-- the next tick so that exchange cannot wake the sea on its own.
t.store(player, "back")
for _ = 1, hz do
    t.tick()
    woke = sea_processed() or woke
    if woke then
        break
    end
end
assert(woke, "the stroke wakes the lower sea")

assert(table.find(t.stored(player, "back"), "mop") ~= nil, "the wet mop is stowed")
