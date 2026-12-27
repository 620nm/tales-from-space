-- Sealed dewars isolate the chemistry from the furnace's feed and outlet controls.
t.world(
    [==[(
    name: "tholin samples",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "cold": (rows: [("tholin_slurry:liquid", 1.0)], temperature_k: 200.0, amount: total),
        "below": (rows: [("tholin_slurry:liquid", 1.0)], temperature_k: 519.0, amount: total),
        "onset": (rows: [("tholin_slurry:liquid", 1.0)], temperature_k: 520.0, amount: total),
        "hot": (rows: [("tholin_slurry:liquid", 16.0)], temperature_k: 850.0, amount: total),
        "trace": (rows: [("tholin_slurry:liquid", 1.0), ("o2", 0.009)], temperature_k: 639.0, amount: total),
        "hold": (rows: [("tholin_slurry:liquid", 1.0), ("o2", 0.01)], temperature_k: 639.0, amount: total),
        "burn": (rows: [("tholin_slurry:liquid", 0.01), ("o2", 0.25), ("n2", 8.0)], temperature_k: 640.0, amount: total),
        "dry": (rows: [("tholin:solid", 1.0)], temperature_k: 850.0, amount: total),
    },
    levels: [(
        rows: ["###########", "#.........#", "###########"],
        structures: [
            (1, 1, "player_spawn"),
            (2, 1, "dewar", { "blend": "cold" }),
            (3, 1, "dewar", { "blend": "below" }),
            (4, 1, "dewar", { "blend": "onset" }),
            (5, 1, "dewar", { "blend": "hot" }),
            (6, 1, "dewar", { "blend": "trace" }),
            (7, 1, "dewar", { "blend": "hold" }),
            (8, 1, "dewar", { "blend": "burn" }),
            (9, 1, "dewar", { "blend": "dry" }),
        ],
    )],
    roof: ["...........", "...........", "..........."],
)]==],
    0
)

t.join()

local function sample(x: number): SpecMatterVessel
    local vessel = assert(t.vessel_at(x, 1, "dewar"), `missing dewar at {x}`)
    local slurry = vessel.contents.tholin_slurry
    assert(not slurry or (slurry.gas or 0) == 0, `slurry vapor in dewar {x}`)
    return vessel
end

local function near(actual: number?, expected: number, what: string): ()
    assert(
        actual ~= nil and math.abs(actual - expected) < 1e-6,
        `{what}: expected {expected}, got {actual}`
    )
end

-- Molar masses in g/mol from content/substances. Count only the stated product phases.
local function cracked(x: number, dose: number, oxygen: number): ()
    local vessel = sample(x)
    local mix = vessel.contents
    assert(not mix.tholin_slurry, `uncracked slurry in dewar {x}`)
    near(vessel.moles, 8 * dose + oxygen, "whole dose recovered")
    local grams = 0
    local function product(moles: number?, ratio: number, molar_mass: number, name: string): ()
        near(moles, ratio * dose, name)
        grams += (moles or 0) * molar_mass
    end
    product(mix.polymer_resin.solid, 1, 112.22, "resin")
    product(mix.methane.gas, 2, 16.043, "methane")
    product(mix.hcn.gas, 2, 27.025, "hydrogen cyanide")
    product(mix.ammonia.gas, 1, 17.032, "ammonia")
    product(mix.carbon.solid, 2, 12.011, "carbon")
    near(grams, 239.41 * dose, "cracking conserves mass")
end

-- Catch the first reaction step. A slow trickle over several seconds would
-- otherwise look like full-rate cracking of this 3.65 L charge at 850 K.
for _ = 1, 6 * t.tick_hz() do
    t.run_ticks(1)
    if sample(5).contents.carbon then
        break
    end
end
cracked(5, 16, 0)

t.run_seconds(6)
for x = 2, 3 do
    local vessel = sample(x)
    near(vessel.contents.tholin_slurry.liquid, 1, "below 520 K the full charge stays liquid")
    near(vessel.pressure_kpa, 0, "no boil-off")
end
cracked(4, 1, 0)
cracked(6, 1, 0.009)
near(sample(7).contents.tholin_slurry.liquid, 1, "oxygen blocks cracking below ignition")
near(sample(9).contents.tholin.solid, 1, "dry HCN polymer survives the same heat")

local burn = sample(8)
local exhaust = burn.contents
assert(burn.temp_k > 640, "oxygenated slurry lights at 640 K")
assert(not exhaust.carbon and not exhaust.polymer_resin, "burning leaves no coke or resin")
local fuel = exhaust.tholin_slurry
local burned = 0.01 - (if fuel then fuel.liquid or 0 else 0)
assert(burned > 0, "ignition consumes liquid slurry")
near(exhaust.co2.gas, 14 * burned, "carbon dioxide")
near(exhaust.water.gas, 14.5 * burned, "steam")
near(exhaust.n2.gas, 8 + 1.5 * burned, "nitrogen")
near(exhaust.o2.gas, 0.25 - 21.25 * burned, "oxygen consumed")
assert(#t.script_errors() == 0, "samples settled without script errors")
