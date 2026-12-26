-- The upper air keeps its methane gaseous over ten minutes of HCN snow.
-- Nobody joins, so no body warms the generated sheet ice.
local atmos_cell = require("@helpers/atmos_cell")

local SURFACE_K = 200.0 -- content/environments/cryo_hydrocarbon.luau
local TOTAL_KPA = 150.0 -- content/blends/cryo_air.luau
local METHANE_PA = 7500.0 -- content/blends/cryo_air.luau
local METHANE_MOLES = atmos_cell.cell_moles(atmos_cell.density_mol_per_m3(METHANE_PA, SURFACE_K))

t.world(
    [==[(
    name: "cryo ground",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: {
        'o': (composition: ()),
    },
    levels: [
        (
            rows: [
                "ooooo",
                "ooooo",
                "ooooo",
            ],
            structures: [(2, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)

local sky = t.environment()
assert(sky.id == "cryo_hydrocarbon", "a 200 K map rolls the cryo-hydrocarbon world, got " .. sky.id)
local profile = assert(sky.profile)
assert(profile.sink_k == SURFACE_K and profile.surface_temperature_k == SURFACE_K, "balanced at 200 K")
assert(math.abs(profile.gravity_m_s2 - 9.80665) < 1e-6, "the ground has standard gravity")
assert(assert(profile.atmosphere).blend == "cryo_air", "under its upper air")
local blank = assert(t.composition(2, 1))
assert(
    blank.resolved_substrate == "ice_floor",
    "a blank tile stands on the sheet-ice surface, got " .. tostring(blank.resolved_substrate)
)

local PROBES = { { x = 0, y = 0 }, { x = 2, y = 1 }, { x = 4, y = 2 } }

-- The air and snow share sensible heat. Only the extra HCN gas over the
-- initial charge can account for cooling, at the cost of sublimation.
local INITIAL_HCN = atmos_cell.cell_moles(atmos_cell.density_mol_per_m3(200, SURFACE_K))
local function expected_kelvin(gas: { [string]: number }, frost: number): number
    local hcn = gas.hcn or 0
    local capacity = gas.n2 * 20 + gas.methane * 27.4 + hcn * 27.6 + frost * 46
    local extra = hcn - INITIAL_HCN
    assert(extra >= -1e-6 and extra <= INITIAL_HCN * (208.45 / 200 - 1), `vapor above ambient: {extra}`)
    return SURFACE_K - extra * (25220 + 8406) / capacity
end

local function still_cold_and_dry(when: string): ()
    for _, at in PROBES do
        local where = when .. " (" .. at.x .. ", " .. at.y .. ")"
        local air_k = assert(t.room_temperature(at.x, at.y))
        local gas = assert(t.room_gas(at.x, at.y))
        local frost = assert(t.room_solid(at.x, at.y)).hcn or 0
        local expected = expected_kelvin(gas, frost)
        assert(math.abs(air_k - expected) < 0.01, `{where} air at {air_k} K vs {expected} K from sublimation`)
        local deck_k = assert(t.deck(at.x, at.y), "the ground has a deck " .. where).temperature
        assert(math.abs(deck_k - SURFACE_K) < 0.01, "ground at 200 K " .. where .. ": " .. deck_k)
        local kpa = assert(t.room_pressure(at.x, at.y))
        assert(math.abs(kpa - TOTAL_KPA) < 0.5, "at 1.5 bar " .. where .. ", got " .. kpa)
        assert((gas.o2 or 0) == 0, "no oxygen " .. where)
        local methane = gas.methane or 0
        assert(
            math.abs(methane - METHANE_MOLES) < METHANE_MOLES * 0.01,
            "the methane is all gas " .. where .. ": " .. methane .. " of " .. METHANE_MOLES
        )
        local liquid = t.room_liquid(at.x, at.y)
        local puddle = if liquid then liquid.methane or 0 else 0
        assert(puddle < 1e-6, "and none of it rains out " .. where .. ", got " .. puddle .. " L")
    end
end

t.run_ticks(4)
still_cold_and_dry("at once")
t.run_seconds(600)
still_cold_and_dry("ten minutes on")
