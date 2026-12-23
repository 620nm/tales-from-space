local ignition_room = require("@helpers/ignition_room")

-- FUEL GASES LIGHT THEMSELVES ONCE HOT ENOUGH, IN A ROOM AND IN A CORKED BOTTLE.
--
-- 1. In a sealed room of air each fuel sits unlit just under its autoignition
--    temperature. Just over it, it burns with no source in the room.
-- 2. The flame then lights its own tile, and the tile, now both lit and hot,
--    still burns at one rate, with every atom accounted for.
-- 3. A corked 50 mL bottle of hydrogen and oxygen does the same. It has no
--    pressure rating, so it holds; a rated flask is strained.
type Fuel = {
    id: string,
    -- Kelvin, content/lib/fuel_burns.luau.
    lights_at: number,
    -- The share of the fuel one pass burns at full speed.
    share: number,
    oxygen: number,
    water: number,
    co2: number,
}
local FUELS: { Fuel } = {
    { id = "hydrogen", lights_at = 847, share = 1 / 2, oxygen = 0.5, water = 1, co2 = 0 },
    { id = "methane", lights_at = 810.15, share = 1 / 9, oxygen = 2, water = 2, co2 = 1 },
    { id = "ethane", lights_at = 745.15, share = 1 / 9, oxygen = 3.5, water = 3, co2 = 2 },
    { id = "hcn", lights_at = 811.15, share = 1 / 9, oxygen = 1.25, water = 0.5, co2 = 1 },
    { id = "ethanol", lights_at = 636.15, share = 1 / 9, oxygen = 3, water = 3, co2 = 2 },
}
local FUEL_MOL = 3.0
local TILE = { x = 1, y = 1 }

local function total(key: string): number
    return t.matter_totals().substances[key] or 0
end

local function hot_room(fuel: Fuel, kelvin: number)
    ignition_room.build({
        rows = { "###", "#.#", "###" },
        spawn = TILE,
        spills = {
            { x = 1, y = 1, fuel_rows = `("{fuel.id}:gas", {FUEL_MOL}), `, temperature_k = kelvin },
        },
    })
end

for _, fuel in FUELS do
    local id = fuel.id
    hot_room(fuel, fuel.lights_at - 5)
    t.run_seconds(10)
    assert(math.abs(total(id) - FUEL_MOL) < 1e-6, id .. " needs a spark under its temperature")
    assert(#t.ledger_rows("IgnitionAt") == 0, id .. ": and no fire is recorded")

    hot_room(fuel, fuel.lights_at + 25)
    local oxygen, water, co2 = total("o2"), total("water"), total("co2")
    local held, energy_j = total(id), t.matter_totals().energy_j
    local joules_per_mol: { number } = {}
    for _ = 1, 40 do
        t.tick()
        local now, now_j = total(id), t.matter_totals().energy_j
        if now < held then
            assert(math.abs((held - now) / held - fuel.share) < 1e-6, `{id} burns at one rate: {(held - now) / held}`)
            joules_per_mol[#joules_per_mol + 1] = (now_j - energy_j) / (held - now)
        end
        held, energy_j = now, now_j
    end
    assert(#joules_per_mol >= 3, id .. " lights itself over its temperature")
    -- The first pass lit itself and the next ones carry the latch.
    local first, second = joules_per_mol[1], joules_per_mol[2]
    assert(first > 0 and math.abs(second / first - 1) < 0.03, `{id} gives one heat: {first} and {second} J/mol`)
    local row: any = assert(t.ledger_rows("IgnitionAt")[1], id .. ": the fire is on the record")
    assert(string.find(row.rule, id .. "_autoignition", 1, true) ~= nil, "as its own: " .. row.rule)
    -- Ethanol's spark window ends at 312 K, so a hot tile of it takes no latch.
    local latched = #ignition_room.latch_edges(true) > 0
    assert(latched == (id ~= "ethanol"), id .. ": the flame lights its own tile")
    local burned = FUEL_MOL - held
    assert(math.abs(oxygen - total("o2") - burned * fuel.oxygen) < 1e-6, id .. ": oxygen balances")
    assert(math.abs(total("water") - water - burned * fuel.water) < 1e-6, id .. ": water balances")
    assert(math.abs(total("co2") - co2 - burned * fuel.co2) < 1e-6, id .. ": carbon balances")
end

-- ---------------------------------------------------------------
-- 3. Vessels, from a charge already hot.
-- ---------------------------------------------------------------
local function charged(kind: string, hydrogen_mol: number, kelvin: number): SpecObservedTarget
    local p = ignition_room.build({
        rows = { "####", "#..#", "####" },
        spawn = TILE,
        spills = {},
        items = `(2, 1, "{kind}", \{ "blend": "mix" }),`,
        blends = `"mix": (rows: [("hydrogen:gas", {hydrogen_mol}), ("o2:gas", {hydrogen_mol / 2})], temperature_k: {kelvin}, amount: total),`,
    })
    return assert(t.target_at(p, 2, 1, kind), kind)
end

-- One atmosphere of the electrolyzer's mix, as it was before it was heated.
local BOTTLE_MOL = 0.0014
charged("bottle", BOTTLE_MOL, 835)
t.run_seconds(5)
assert(math.abs(total("hydrogen") - BOTTLE_MOL) < 1e-9, "a bottle at 835 K does not burn")

local bottle = charged("bottle", BOTTLE_MOL, 900)
local oxygen = total("o2")
t.run_seconds(3)
local burned = BOTTLE_MOL - total("hydrogen")
assert(burned >= BOTTLE_MOL / 2 - 1e-9, `at 900 K it does: {burned} mol`)
assert(math.abs(oxygen - total("o2") - burned / 2) < 1e-9, "with its oxygen")
assert(math.abs(total("water") - burned) < 1e-9, "to steam")
assert(assert(t.vessel(bottle)).temp_k > 1200, "and heats the glass")
local record: any = assert(t.ledger_rows("ReactedInHolder")[1], "the bottle's burn is on the record")
assert(string.find(record.rule, "hydrogen_autoignition", 1, true) ~= nil, "by its rule: " .. record.rule)

-- 9 MPa in a flask rated to 10 is inside its rating until it burns.
local flask = charged("lab_flask", 1.6, 900)
local before_kpa = assert(t.vessel(flask)).pressure_kpa
assert(before_kpa < 10000, `the flask starts inside its rating: {before_kpa} kPa`)
t.run_seconds(3)
assert(assert(t.vessel(flask)).pressure_kpa > before_kpa, "the burn raises its pressure")
assert(#t.ledger_rows("pressure_damaged") > 0, "past what the glass is rated to")
