-- THE MEDICINE TRUNK (rungs one through four: naphtha, sealed chlorine,
-- phenol, libital). Siblings cover multiver + dosing
-- (`chem_trunk_multiver_dose_test.luau`) and endothermic aiuri
-- (`chem_trunk_aiuri_test.luau`).
local chem_trunk = require("@helpers/chem_trunk")
local ui_controls = require("@helpers/ui_controls")

local NOZZLE_K = chem_trunk.NOZZLE_K
local LEG = chem_trunk.LEG
local CHLORINE = chem_trunk.CHLORINE
local near = chem_trunk.near
local amount = chem_trunk.amount

local bench = chem_trunk.open_bench("medicine bench", '(1, 2, "beaker"), (3, 2, "bottle")')
local p = bench.player
local dispenser = bench.dispenser
local heater = bench.heater
local a = assert(t.target_at(p, 1, 2, "beaker"))
local jar = assert(t.target_at(p, 3, 2, "bottle"))

-- ---------------------------------------------------------------
-- ONE: NAPHTHA, WHICH IS THE ONLY RUNG A BEAKER CAN DO.
-- ---------------------------------------------------------------
bench.take(a, 1, 2)
bench.dock(dispenser, 1, 1)
bench.panel(dispenser, 1, 1)
bench.dial_to(LEG)
bench.press("naphtha")
t.run_seconds(20)
near(amount(a, "naphtha"), LEG, 1e-6, "the naphtha press landed")
bench.eject()
bench.put_down()

-- ---------------------------------------------------------------
-- TWO: AND THEN THE BOTTLE, WHICH IS THE RUNG NOTHING ELSE CAN DO.
-- ---------------------------------------------------------------
bench.take(jar, 3, 2)
bench.dock(dispenser, 1, 1)
bench.panel(dispenser, 1, 1)
bench.dial_to(CHLORINE)
bench.press("chlorine")
t.run_seconds(10)
near(amount(jar, "chlorine"), CHLORINE, 1e-9, "the whole press landed, because there is a lid")
assert(
    assert(t.holder_k(jar)) > NOZZLE_K + 40.0,
    "and the latent heat is where the temperature went: " .. tostring(t.holder_k(jar))
)

-- A container LYING ON THE DECK trades heat with its tile every atmos
-- pass (matter/vessel/heat.rs); a docked or carried one is insulated.
bench.eject()
bench.put_down()
t.run_seconds(600)
local cooled = assert(t.vessel(jar))
assert(cooled.temp_k < 320.0, "the deck took the heat back: " .. cooled.temp_k)
assert(
    (cooled.contents.chlorine.liquid or 0) > 0.5 * CHLORINE,
    "and most of it is standing as LIQUID chlorine: " .. tostring(cooled.contents.chlorine.liquid)
)

-- ---------------------------------------------------------------
-- THREE: PHENOL. Three legs, and one of them is a phase.
-- ---------------------------------------------------------------
bench.take(a, 2, 2)
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, jar)))
t.tick()
near(amount(jar, "naphtha"), LEG, 1e-9, "the naphtha went into the bottle")
near(amount(a, "naphtha"), 0.0, 1e-9, "and the beaker is empty")
bench.put_down()

bench.take(jar, 2, 2)
bench.dock(dispenser, 1, 1)
bench.panel(dispenser, 1, 1)
bench.dial_to(LEG)
bench.press("water")
bench.eject()
bench.put_down()

t.run_seconds(180)
near(amount(jar, "phenol"), 3.0 * LEG, 1e-4, "three of phenol for one of each leg")
near(amount(jar, "naphtha"), 0.0, 1e-4, "and the naphtha is gone")
near(amount(jar, "water"), 0.0, 1e-4, "and so is the water")
assert(amount(jar, "chlorine") > 0.0, "with chlorine to spare, which is the point of the excess")

-- ---------------------------------------------------------------
-- FOUR: LIBITAL, WHICH IS WHAT THE REACTION CHAMBER IS FOR.
-- ---------------------------------------------------------------
bench.take(jar, 2, 2)
bench.dock(dispenser, 1, 1)
bench.panel(dispenser, 1, 1)
bench.dial_to(LEG)
bench.press("saltpeter")
near(amount(jar, "saltpeter"), LEG, 2e-3, "a press of saltpeter")
bench.eject()

bench.dock(heater, 3, 1)
bench.panel(heater, 3, 1)
ui_controls.set(p, "temperature", 800)
ui_controls.toggle(p, "on")

t.run_seconds(120)
assert(
    assert(t.holder_k(jar)) > 690.0,
    "the chamber reached the plateau: " .. tostring(t.holder_k(jar))
)
near(amount(jar, "libital"), 3.0 * LEG, 1e-4, "three of libital for one of saltpeter")
near(amount(jar, "saltpeter"), 0.0, 1e-4, "which spent every mole of it")
near(amount(jar, "phenol"), 2.0 * LEG, 1e-4, "and two thirds of the phenol is still standing")

ui_controls.toggle(p, "on")
bench.eject()
bench.put_down()
