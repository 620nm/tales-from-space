-- THE MEDICINE TRUNK (rung seven: endothermic aiuri freezing itself out of its
-- window and finishing on the chamber hotplate), split from `chem_trunk_test.luau`.
local chem_trunk = require("@helpers/chem_trunk")
local ui_controls = require("@helpers/ui_controls")

local LEG = chem_trunk.LEG
local near = chem_trunk.near
local amount = chem_trunk.amount

local bench = chem_trunk.open_bench("cold bench", '(3, 2, "bottle")')
local p = bench.player
local dispenser = bench.dispenser
local heater = bench.heater
local flask = assert(t.target_at(p, 3, 2, "bottle"))

-- Ammonia first, and the same wait the chlorine needed: a condensable
-- gas pressed into a sealed vessel arrives with its latent heat still
-- in it.
bench.take(flask, 3, 2)
bench.dock(dispenser, 1, 1)
bench.panel(dispenser, 1, 1)
bench.dial_to(LEG)
bench.press("ammonia")
t.run_seconds(10)
near(amount(flask, "ammonia"), LEG, 1e-9, "the whole press landed, because there is a lid")
bench.eject()
bench.put_down()
t.run_seconds(600)
local settled_k = t.holder_k(flask)
assert(assert(settled_k) < 320.0, "the deck took the condensation heat back: " .. settled_k)
assert(
    (assert(t.vessel(flask)).contents.ammonia.liquid or 0) > 0.0,
    "and there is LIQUID ammonia standing in it"
)

-- ...and then the acid, which is a button of its own now
-- (machines/chem_dispenser.luau).
bench.take(flask, 2, 2)
bench.dock(dispenser, 1, 1)
bench.panel(dispenser, 1, 1)
bench.dial_to(LEG)
bench.press("sulfuric_acid")
near(amount(flask, "sulfuric_acid"), LEG, 1e-9, "a press of sulfuric acid")

-- Six seconds is three holder steps, in a DOCKED vessel, which is
-- insulated from the deck (matter/vessel/heat.rs). Nothing warms this but
-- the reaction, and the reaction is the thing taking heat out.
t.run_seconds(6)
assert(amount(flask, "aiuri") > 0.0, "it started: " .. amount(flask, "aiuri") .. " mol")
assert(
    assert(t.holder_k(flask)) < assert(settled_k) - 100.0,
    "and it froze itself doing it: " .. assert(t.holder_k(flask)) .. " K, from " .. settled_k
)

-- Which is exactly why it goes on the hotplate. The chamber pushes back
-- against the endotherm every pass, and what stalled finishes.
bench.eject()
bench.dock(heater, 3, 1)
bench.panel(heater, 3, 1)
ui_controls.set(p, "temperature", 320)
ui_controls.toggle(p, "on")
t.run_seconds(600)
assert(
    amount(flask, "aiuri") > 1.5 * LEG,
    "and the chamber saw it through: " .. amount(flask, "aiuri") .. " mol"
)
assert(
    amount(flask, "sulfuric_acid") < 0.2 * LEG,
    "spending nearly all the acid: " .. amount(flask, "sulfuric_acid")
)
