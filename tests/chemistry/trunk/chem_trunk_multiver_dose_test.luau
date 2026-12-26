-- THE MEDICINE TRUNK (rungs five and six: multiver narrow window and libital
-- bloodstream dosing + ledger attribution), split from `chem_trunk_test.luau`.
local chem_trunk = require("@helpers/chem_trunk")
local composition = require("@helpers/composition")
local ui_controls = require("@helpers/ui_controls")

local LEG = chem_trunk.LEG
local near = chem_trunk.near
local amount = chem_trunk.amount

local bench = chem_trunk.open_bench("multiver and dose bench", '(3, 3, "beaker"), (2, 3, "beaker.libital")')
local p = bench.player
local dispenser = bench.dispenser
local heater = bench.heater
local b = assert(t.target_at(p, 3, 3, "beaker"))
local med = assert(t.target_at(p, 2, 3, "beaker.libital"))

-- ---------------------------------------------------------------
-- FIVE: MULTIVER, AND A WINDOW WITH A CEILING ON IT.
-- ---------------------------------------------------------------
bench.take(b, 3, 3)
bench.dock(dispenser, 1, 1)
bench.panel(dispenser, 1, 1)
bench.dial_to(LEG)
bench.press("ash")
bench.press("salt")
near(amount(b, "ash"), LEG, 1e-9, "a press of ash")
near(amount(b, "salt"), LEG, 1e-9, "and a press of salt")
bench.eject()

bench.dock(heater, 3, 1)
bench.panel(heater, 3, 1)
ui_controls.set(p, "temperature", 370)
ui_controls.toggle(p, "on")
t.run_seconds(120)

local warm = t.holder_k(b)
assert(assert(warm) > 360.0 and assert(warm) < 380.0, "the chamber is ten kelvin short: " .. warm)
near(amount(b, "multiver"), 0.0, 1e-12, "and ten kelvin short is nothing at all")
near(amount(b, "ash"), LEG, 1e-9, "with every mole of ash still standing")

ui_controls.set(p, "temperature", 400)
t.run_seconds(120)
assert(assert(t.holder_k(b)) > 385.0, "the chamber crossed the floor: " .. tostring(t.holder_k(b)))
near(amount(b, "multiver"), 2.0 * LEG, 1e-4, "two of multiver for one of each leg")
near(amount(b, "ash"), 0.0, 1e-4, "which spent all the ash")
near(amount(b, "salt"), 0.0, 1e-4, "and all the salt")

ui_controls.toggle(p, "on")
bench.eject()
bench.put_down()

-- ---------------------------------------------------------------
-- SIX: AND SOMEBODY DRINKS IT.
-- ---------------------------------------------------------------
t.set_health(p, { brute = 30.0 })
t.tick()
near(ui_controls.number(t.health(p).brute), 30.0, 1e-3, "a crewman with bruises")

bench.take(med, 2, 3)
composition.click_deck(p, 2, 2)
t.tick()
local dose = t.circulation(p).libital or 0
assert(dose > 0.015, "the swig reached the bloodstream: " .. dose .. " mol")
local hurt = ui_controls.number(t.health(p).brute)

local ticks = math.ceil(dose / 0.003)
t.run_seconds(60)
near(t.circulation(p).libital or 0, 0.0, 1e-9, "the dose is spent")
near(
    hurt - ui_controls.number(t.health(p).brute),
    (dose / 0.003) * 1.5,
    1e-2,
    "and total healing scales proportionally with dose"
)

local function pool_amount(row: SpecLedgerRow, id: string): number
    for _, value in ui_controls.array(row.pools or {}) do
        local entry = ui_controls.array(value)
        if entry[1] == id then
            return ui_controls.number(entry[2])
        end
    end
    return 0
end
local dosed = 0
local first_heal: number? = nil
for _, row in t.ledger_rows("Healed") do
    if row.actor.kind == "script" and row.actor.file == "substances/libital.luau" then
        dosed += 1
        local amt = pool_amount(row, "brute")
        assert(amt > 0 and amt <= 1.5 + 1e-6, "dosed tick heals within 0..1.5 brute: " .. tostring(amt))
        if first_heal == nil then
            first_heal = amt
        end
    end
end
assert(
    dosed >= ticks - 1,
    ("every tick of it is a row of its own: %d rows for %d ticks"):format(dosed, ticks)
)
near(assert(first_heal), 1.5, 1e-6, "first full libital tick heals 1.5 brute")
local worn = 0
for _, row in t.ledger_rows("ComponentWorn") do
    if row.actor.kind == "script" and row.actor.file == "substances/libital.luau" then
        worn += 1
    end
end
assert(
    worn == dosed,
    ("each dosed tick wears the liver: %d worn vs %d healed"):format(worn, dosed)
)

local settled = ui_controls.number(t.health(p).brute)
t.run_seconds(60)
near(ui_controls.number(t.health(p).brute), settled, 1e-3, "an empty bloodstream heals nobody")
bench.put_down()
