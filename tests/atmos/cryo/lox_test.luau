-- Two sealed canisters at 3 bar under the same 200 K sky. The one
-- charged at ambient temperature stays gaseous. Oxygen chilled to 94 K
-- condenses on the first settle and comes to rest on its saturation line.
--
-- O2's line is its boil spelling (the `o2` substance: boils 90.2 K at one
-- atmosphere, l_vap 6820 J/mol):
--   p_sat(T) = 101.325 kPa * exp(-6820/8.314 * (1/T - 1/90.2)),
--   p_sat(94) = 101.325 * exp(0.3677) = 146.3 kPa.
-- The charge is 3 bar of gas at 94 K in the 2000 L shell
-- (content/structures/atmos/canister.luau): n = 300000 * 2 / (8.314 * 94).
local R = 8.314
local COLD_K = 94.0
local AMBIENT_K = 200.0
local SHELL_M3 = 2.0
local CHARGE_PA = 300000.0
local AMBIENT_MOLES = CHARGE_PA * SHELL_M3 / (R * AMBIENT_K)
local CHARGE_MOLES = CHARGE_PA * SHELL_M3 / (R * COLD_K)

local O2_BOIL_K = 90.2
local O2_L_VAP = 6820.0
local ONE_ATMOSPHERE_KPA = 101.325

local function saturation_kpa(kelvin: number): number
    return ONE_ATMOSPHERE_KPA * math.exp(-O2_L_VAP / R * (1.0 / kelvin - 1.0 / O2_BOIL_K))
end
assert(math.abs(saturation_kpa(COLD_K) - 146.3) < 0.5, "the line this spec reads against")

local MAP = [==[(
    name: "oxygen outdoors",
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
            structures: [
                (1, 1, "player_spawn"),
                (2, 1, "canister", { "blend": "ambient_charge" }),
                (3, 1, "canister", { "blend": "oxygen_charge" }),
            ],
        ),
    ],
    blends: {
        "ambient_charge": (rows: [("o2:gas", %.3f)], temperature_k: 200.0, amount: total),
        "oxygen_charge": (rows: [("o2:gas", %.3f)], temperature_k: 94.0, amount: total),
    },
)]==]

t.world(MAP:format(AMBIENT_MOLES, CHARGE_MOLES), 0, "free_build")
assert(t.environment().id == "cryo_hydrocarbon", "a 200 K map rolls the cryo-hydrocarbon world")

local function check_ambient(): ()
    local bottle = assert(t.vessel_at(2, 1, "canister"))
    local o2 = assert(bottle.contents.o2)
    assert(math.abs(bottle.temp_k - AMBIENT_K) < 0.1, "the control stays at 200 K")
    assert(math.abs(bottle.pressure_kpa - CHARGE_PA / 1000) < 0.1, "the control stays at 3 bar")
    assert((o2.liquid or 0) == 0 and (o2.solid or 0) == 0, "ambient oxygen never condenses")
    assert(math.abs((o2.gas or 0) - AMBIENT_MOLES) < 0.01, "the full charge stays gaseous")
end

local function oxygen(): (SpecMatterVessel, number)
    local bottle = assert(t.vessel_at(3, 1, "canister"), "the canister is a vessel")
    local o2 = bottle.contents.o2
    return bottle, if o2 then o2.liquid or 0 else 0
end

-- A held mixture settles (reacts, then takes its phase step) on the
-- metabolism cadence, not every tick: the pack's `metabolism_seconds`,
-- the engine default of 2 s (the engine's docs/CONTENT-SCHEMA.md). One
-- of those passes is the first moment the canister can condense.
t.run_seconds(2)
check_ambient()
local early_bottle, early_lox = oxygen()
assert(early_bottle.volume_l == SHELL_M3 * 1000, "the 2000 L shell, got " .. early_bottle.volume_l)
assert(early_lox > 0, "3 bar of oxygen at 94 K condenses on the first settle")
-- The flash warms the shell with its latent heat, to where the line
-- reaches the gas's own pressure (about 102 K).
assert(
    early_bottle.temp_k > COLD_K,
    "the latent heat warms the bottle: " .. early_bottle.temp_k .. " K"
)

t.run_seconds(600)
check_ambient()
local bottle, lox = oxygen()
assert(lox >= early_lox, "the liquid stays: " .. early_lox .. " mol then " .. lox)
assert(lox < CHARGE_MOLES, "with a headspace of gas over it")
local line = saturation_kpa(bottle.temp_k)
assert(
    math.abs(bottle.pressure_kpa - line) < line * 0.03,
    "its headspace sits on oxygen's saturation line: " .. bottle.pressure_kpa .. " against " .. line
)
