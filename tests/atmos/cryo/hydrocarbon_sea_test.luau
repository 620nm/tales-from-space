-- Carved columns 3-6 fill a whole outdoor cell below the ice bank at level 0.
-- At (8, 1) a second pool stands 1.5 m deep under the upper air.
-- Both retain their 94 K methane-ethane blend over ten minutes.
t.world(
    [==[(
    name: "methane sea",
    needs: ["gravity"],
    levels_below_ground: 1,
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(94.0)),
    legend: {
        'o': (outdoors: true, composition: ()),
        's': (outdoors: true, composition: (substrate: Named("ground"), material: Named("hydrocarbon_sea"))),
    },
    ground: (
        legend: {
            'w': (liquid: Some("hydrocarbon_sea")),
            '#': (height: 1, material: Some(Blend("ice_bedrock"))),
        },
        rows: ["...wwww###", "...wwww#.#", "...wwww###"],
    ),
    levels: [
        (rows: ["oooooooooo", "oooooooooo", "oooooooooo"]),
        (
            rows: ["oooooooooo", "ooooooooso", "oooooooooo"],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)
assert(t.environment().id == "cryo_hydrocarbon", "a 94 K map rolls the cryo-hydrocarbon world")

type SeaCell = { x: number, y: number, methane_l: number, ethane_l: number }

local SURFACE_K = 94.0 -- content/environments/cryo_hydrocarbon.luau
local SHORE_LEVEL = 0
local BASIN_LEVEL = -1
local FILL_TOLERANCE_L = 1
-- The methane share of the sea's volume at 70:30 by mole, from the molar
-- volumes content/blends/hydrocarbon_sea.luau adds: 0.7 * 16.043 / 0.42
-- over that plus 0.3 * 30.069 / 0.65.
local METHANE_ML = 0.7 * 16.043 / 0.42
local ETHANE_ML = 0.3 * 30.069 / 0.65
local METHANE_SHARE = METHANE_ML / (METHANE_ML + ETHANE_ML)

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

local function sample_sea(x: number, y: number, level: number, expected_l: number, when: string): SeaCell
    local where = `{when} ({x}, {y}, {level})`
    local liquid = room_liquid(x, y, level)
    local methane_l = liquid.methane or 0
    local ethane_l = liquid.ethane or 0
    local total_l = methane_l + ethane_l
    assert(math.abs(total_l - expected_l) < FILL_TOLERANCE_L, `sea volume {where}: {total_l} L against {expected_l} L`)
    local share = methane_l / total_l
    assert(math.abs(share - METHANE_SHARE) < 0.01, `70:30 {where}: {share}`)
    local kelvin = assert(t.room_temperature(x, y, level), `no temperature {where}`)
    assert(math.abs(kelvin - SURFACE_K) < 0.1, `sea temperature {where}: {kelvin} K`)
    return { x = x, y = y, methane_l = methane_l, ethane_l = ethane_l }
end

local function sea_stands(when: string): { SeaCell }
    local cells: { SeaCell } = {}
    for y = 0, 2 do
        for x = 0, 6 do
            local where = when .. " (" .. x .. ", " .. y .. ")"
            local surface = room_liquid(x, y, SHORE_LEVEL)
            local wet = (surface.methane or 0) + (surface.ethane or 0)
            assert(wet < 1e-3, "the shoreline level stays dry " .. where .. ": " .. wet .. " L")
            if x < 3 then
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

t.run_ticks(4)
local initial = sea_stands("at once")
t.run_seconds(600)
for index, cell in sea_stands("ten minutes on") do
    local before = initial[index]
    local where = " at (" .. cell.x .. ", " .. cell.y .. ")"
    local methane_change = cell.methane_l - before.methane_l
    local ethane_change = cell.ethane_l - before.ethane_l
    assert(
        math.abs(methane_change) < FILL_TOLERANCE_L,
        "methane drift" .. where .. ": " .. methane_change .. " L"
    )
    assert(
        math.abs(ethane_change) < FILL_TOLERANCE_L,
        "ethane drift" .. where .. ": " .. ethane_change .. " L"
    )
end

-- The exposed upper pool leaves headspace. A loss below a liter of liquid
-- can still measurably enrich that air in methane.
local gas = assert(t.room_gas(8, 1, SHORE_LEVEL))
local gas_moles = 0
for _, moles in gas do
    gas_moles += moles
end
local pressure_kpa = assert(t.room_pressure(8, 1, SHORE_LEVEL))
local methane_kpa = pressure_kpa * (gas.methane or 0) / gas_moles
local upper_methane_kpa = 7.5 -- content/blends/cryo_air.luau
assert(math.abs(methane_kpa - upper_methane_kpa) < 0.25, `upper sea air retains {upper_methane_kpa} kPa methane, got {methane_kpa}`)
