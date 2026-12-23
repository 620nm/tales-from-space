local ignition_room = require("@helpers/ignition_room")

-- HYDROGEN BURNS IN A ROOM ONCE LIT, TO STEAM, AND NEVER FOR A PROFIT.
--
-- 1. Two parts hydrogen to one of oxygen, over a room of air, sit unlit.
-- 2. A shut canister of the same mix does not burn at 1000 K: a vessel takes no latch.
-- 3. A struck burner lights the room, and 2 H2 + O2 -> 2 H2O.
-- 4. Splitting water or ice, burning the gases at any temperature and bringing
--    the steam back never gives back more than the electrolyzer spends.
local HYDROGEN_MOL = 2.0
local ROOM_K = 293.15
-- The electrolyzer's price (content/lib/process/electrolyzer.luau).
local water_energy = t.content_module("matter/water_energy") :: any

local function total(key: string): number
    return t.matter_totals().substances[key] or 0
end

local spills: { ignition_room.Spill } = {}
for x = 1, 4 do
    spills[#spills + 1] = {
        x = x,
        y = 1,
        fuel_rows = `("hydrogen:gas", {HYDROGEN_MOL}), `,
    }
end
local p = ignition_room.build({
    rows = { "######", "#....#", "######" },
    spawn = { x = 1, y = 1 },
    items = '(2, 1, "burner"), (4, 1, "bottle"),',
    structures = '(3, 1, "canister"),',
    spills = spills,
    oxygen_mol = ignition_room.AIR_O2 + HYDROGEN_MOL / 2,
})

-- ---------------------------------------------------------------
-- 1 and 2. Unlit, and sealed.
-- ---------------------------------------------------------------
local CANISTER: { x: number, y: number, level: number? } = { x = 3, y = 1 }
local HOT: SpecChargeOptions = { temperature = 1000 }
assert(t.charge(CANISTER, "hydrogen", 20, HOT), "hot hydrogen in the canister")
assert(t.charge(CANISTER, "o2", 10, HOT), "and oxygen for it")
local function canister(): SpecMatterVessel
    return assert(t.vessel_at(CANISTER.x, CANISTER.y, "canister"), "the canister")
end
local unlit = total("hydrogen")
t.run_seconds(1)
assert(canister().temp_k > 847, "the canister is past hydrogen's autoignition point")
t.run_seconds(60)
assert(math.abs(total("hydrogen") - unlit) < 1e-6, "with no spark neither mix reacts")
assert(#t.ledger_rows("IgnitionAt") == 0, "and no fire is recorded")

-- What a mole holds, off the pack's own numbers.
local bottle = assert(t.target_at(p, 4, 1, "bottle"), "an empty bottle")
type Phase = "solid" | "liquid" | "gas"
local function held_j(substance: string, phase: Phase, temp_k: number): number
    local held, before_j = total(substance), t.matter_totals().energy_j
    local options: SpecChargeOptions = { phase = phase, temperature = temp_k }
    local charged = if phase == "gas"
        then t.charge(CANISTER, substance, 0.1, options)
        else t.charge(bottle, substance, 0.1, options)
    assert(charged, `a charge of {phase} {substance} at {temp_k} K`)
    return (t.matter_totals().energy_j - before_j) / (total(substance) - held)
end
local function gases_j(temp_k: number): number
    return held_j("hydrogen", "gas", temp_k) + 0.5 * held_j("o2", "gas", temp_k)
end

-- A charge under water's boiling point rests as liquid, so cooler steam is read
-- off the engine's own straight line, cv * T + b.
local STEAM_J, HOT_STEAM_J = held_j("water", "gas", 400), held_j("water", "gas", 1000)
local function steam_j(temp_k: number): number
    return STEAM_J + (HOT_STEAM_J - STEAM_J) * (temp_k - 400) / 600
end

-- A fire's gain over its gases as `burn_k` steam, and the ledger's books on
-- each side of the split, at every temperature the sweep below asks about.
type Fire = { burn_k: number, gain_j: number }
local fires: { Fire } = {}
for _, burn_k in { 95, 200, 273.15, 293.15, 400, 700, 1000, 1500, 2000 } do
    fires[#fires + 1] = { burn_k = burn_k, gain_j = steam_j(burn_k) - gases_j(burn_k) }
end
type Split = { phase: Phase, water_k: number, gas_k: number, stored_j: number, price_j: number }
local splits: { Split } = {}
for _, row in
    {
        { phase = "solid", water_k = 100 },
        { phase = "solid", water_k = 200 },
        { phase = "solid", water_k = 253.15 },
        { phase = "solid", water_k = 273.15 },
        { phase = "liquid", water_k = 273.15 },
        { phase = "liquid", water_k = 278.15 },
        { phase = "liquid", water_k = 298.15 },
        { phase = "liquid", water_k = 330 },
        { phase = "liquid", water_k = 373 },
        { phase = "liquid", water_k = 420 },
    } :: { { phase: Phase, water_k: number } }
do
    local gas_k = if row.phase == "solid" then 273.15 else row.water_k
    splits[#splits + 1] = {
        phase = row.phase,
        water_k = row.water_k,
        gas_k = gas_k,
        stored_j = gases_j(gas_k) - held_j("water", row.phase, row.water_k),
        price_j = water_energy.split_j_per_mol(row.phase, row.water_k, gas_k),
    }
end
local room_gain_j = steam_j(ROOM_K) - gases_j(ROOM_K)
local kept = assert(canister().contents.hydrogen).gas

-- ---------------------------------------------------------------
-- 3 and 4. Lit, and what the fire gives back.
-- ---------------------------------------------------------------
ignition_room.take_lit_burner(p, 2, 1)
local hydrogen, oxygen, water = total("hydrogen"), total("o2"), total("water")
local before_j = t.matter_totals().energy_j
ignition_room.touch(p, 2, 1)
for _ = 1, 20 do
    if total("hydrogen") < hydrogen then
        break
    end
    before_j = t.matter_totals().energy_j
    t.tick()
end
-- The first tick of the fire, before the room has warmed.
local burned = hydrogen - total("hydrogen")
assert(burned > 0, "the room lights")
local released_j = (t.matter_totals().energy_j - before_j) / burned
-- The rule's own energy: what the ledger rose by, less what steam holds over
-- the gases it came from.
local seen_fire_j = released_j - room_gain_j
local fire_j = water_energy.BURN_J_PER_MOL
assert(
    math.abs(seen_fire_j / fire_j - 1) < 1e-3,
    `the price is worked out from this fire: {seen_fire_j} J/mol seen, {fire_j} priced`
)
local largest_loss = 0
for _, split in splits do
    for _, fire in fires do
        local gain_j = split.stored_j + fire_j + fire.gain_j - split.price_j
        assert(
            gain_j < 0,
            `{split.phase} at {split.water_k} K, burned at {fire.burn_k} K, gains {gain_j} J/mol`
        )
        largest_loss = math.max(largest_loss, -gain_j / split.price_j)
    end
end
assert(largest_loss < 0.03, `the most a loop loses is a small share of the price: {largest_loss}`)
local real_j = 285830
local price_j = water_energy.split_j_per_mol("liquid", 298.15, 298.15)
assert(math.abs(price_j / real_j - 1) < 0.01, `and the price is the real one: {price_j} J/mol`)

local peak_k = 0
ignition_room.run_until(20, 0.25, function()
    peak_k = math.max(peak_k, t.room_temperature(2, 1) or 0)
    return false
end)
local row: any = assert(t.ledger_rows("IgnitionAt")[1], "a fire is on the record")
assert(string.find(row.rule, "hydrogen_fire", 1, true) ~= nil, "a hydrogen one: " .. row.rule)
burned = hydrogen - total("hydrogen")
assert(burned > 7, `most of the room's eight moles burn: {burned}`)
assert(math.abs((oxygen - total("o2")) - burned / 2) < 1e-3, "each takes half a mole of oxygen")
assert(math.abs((total("water") - water) - burned) < 1e-3, "and makes a mole of water")
assert(peak_k > 420, `and the room is hot: {peak_k} K`)
assert(assert(canister().contents.hydrogen).gas == kept, "the canister in the flames keeps its own")
