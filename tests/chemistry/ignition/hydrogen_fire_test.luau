local ignition_room = require("@helpers/ignition_room")

-- HYDROGEN BURNS IN A ROOM ONCE LIT, TO STEAM, AND NEVER FOR A PROFIT.
--
-- 1. Two parts hydrogen to one of oxygen, over a room of air, sit unlit.
-- 2. A shut canister of the same mix does not burn at 1000 K: a vessel takes no latch.
-- 3. A struck burner lights the room, and 2 H2 + O2 -> 2 H2O.
-- 4. Splitting liquid water and burning the gases back to liquid water at the
--    same temperature gives back a little less than the electrolyzer spends.
local HYDROGEN_MOL = 2.0
local ROOM_K = 293.15
-- The electrolyzer's price (content/lib/process/electrolyzer.luau), J/mol.
local SPLIT_J_PER_MOL = 285830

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

-- What a mole holds at room temperature, off the pack's own numbers.
local function held_j(substance: string, charge: () -> boolean): number
    local held, before_j = total(substance), t.matter_totals().energy_j
    assert(charge(), "a charge of " .. substance)
    return (t.matter_totals().energy_j - before_j) / (total(substance) - held)
end
local COOL: SpecChargeOptions = { temperature = ROOM_K }
local hydrogen_j = held_j("hydrogen", function()
    return t.charge(CANISTER, "hydrogen", 10, COOL)
end)
local oxygen_j = held_j("o2", function()
    return t.charge(CANISTER, "o2", 10, COOL)
end)
local bottle = assert(t.target_at(p, 4, 1, "bottle"), "an empty bottle")
local water_j = held_j("water", function()
    return t.charge(bottle, "water", 1, { phase = "liquid", temperature = ROOM_K })
end)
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
local back_j = released_j + hydrogen_j + 0.5 * oxygen_j - water_j
assert(back_j < SPLIT_J_PER_MOL, `burning returns less than splitting costs: {back_j} J/mol`)
assert(back_j > 0.99 * SPLIT_J_PER_MOL, `but nearly all of it: {back_j} J/mol`)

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
