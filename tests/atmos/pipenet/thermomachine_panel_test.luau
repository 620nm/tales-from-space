local conduit_matter = require("@helpers/conduit_matter")
local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")

-- What the panel says while the machine works, and what it says when
-- the station stops paying for it.
--
-- thermomachine_test.luau asks a unit that never had power what it
-- does: nothing, and its panel says "dead". That is the easy half of
-- tg's `on && is_operational`, because a machine that was never fed has
-- nothing to lose. This file is the other half -- a unit that IS fed,
-- IS working, and is halfway through a job when the breaker goes.
--
-- Two things are asserted across that moment and neither is about gas.
--
-- The first is the PANEL AS AN INSTRUMENT. This window is the only one
-- in the atmospherics kit whose readout is a thermometer rather than a
-- pressure (sim/ui/settings/thermo.rs), and its `pipe` row carries a
-- tone that says which SIDE of the dial the gas is on: under it, over
-- it, or on it. That is the whole of "which way is this machine
-- working" for somebody standing in front of it, and it is a fact about
-- the setpoint and the gas together -- so it moves when either does,
-- including when the engineer moves the dial under gas that is already
-- hot.
--
-- The second is that a THERMOSTAT IS NOT A MEMORY. The dial, the
-- switch and the position the gas was left in have to survive a
-- blackout untouched, because a machine that forgot its setting when
-- the lights went out would be one that quietly reverts a cold room to
-- room temperature the moment the shift's first power fault clears.

local T20C = 293.15

-- UI labels are tagged: `plain` carries display text; `keyed` carries a
-- namespaced reference and args. Assertions keep those shapes distinct.
local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function thermo_live(player: number): ui_controls.Record
    return ui_controls.live(ui_controls.state(player))
end

local function pipe_tone(player: number): string?
    local list = ui_controls.node(player, "/readouts", t.ui_document(player))
    for _, row_node in ipairs(ui_controls.rows(list.children or {})) do
        local cells = ui_controls.rows(row_node.children or {})
        if cells[1] and cells[1].text == "Pipe temperature" and cells[2] then
            for _, cls in ipairs((cells[2].class :: { string }?) or {}) do
                local tone = cls:match("^tone%-(.+)$")
                if tone ~= nil then
                    return tone
                end
            end
            return nil
        end
    end
    error("missing Pipe temperature row in rendered tree")
end

local function gauge_pct(player: number): number
    local gauge = ui_controls.node(player, "/thermo/gauge", t.ui_document(player))
    return assert(tonumber(gauge.value), "gauge value must be numeric") * 100.0
end

-- A wired department in miniature, the same shape device_power_test
-- uses: a generator and an APC in the west corner, a branch circuit
-- running east and up under the machine's own tile, and the unit
-- standing at the end of a short charged run. Every powered
-- atmospherics device takes its supply from the branch under its own
-- tile, on the panel's `environment` class (tg's AREA_USAGE_ENVIRON,
-- atmosmachinery.dm:18), so this is the wiring that makes "fed" a fact
-- about a graph rather than about a default. The charged nitrogen blend
-- gives the line ~70 kJ/K of thermal mass (vs. the unit's 5 kJ/K bath),
-- so cutting power across a 2 s electrical boundary leaves well over
-- 100 K of cooling work in front of the unit at any tick rate or phase.
t.world(
    [==[(
    name: "freezer bench",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base")])),
    },
    blends: {
        "charged_line": (rows: [("n2", 12500.0)], temperature_k: 293.15, amount: per_m3),
    },
    levels: [
        (
            rows: [
                "############",
                "#..........#",
                "#ga........#",
                "############",
            ],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("charged_line")),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("charged_line")),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [(5, 2, "player_spawn"), (5, 1, "thermomachine"), (2, 2, "apc")],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
    ],

)]==],
    7
)

local p = t.join()
t.tick()
t.run_seconds(3) -- the electrical pass is 0.5 Hz; let one land

assert(assert(t.structure_at(5, 1)).id == "thermomachine", "a unit stands on the bench")
assert(assert(t.structure_at(5, 1)).state == "off", "switched off out of the crate")
-- Whether the bench's APC is delivering the class the unit draws.
local function feeding(): boolean
    return assert(assert(t.store_at(2, 2)).delivering).environment == true
end
assert(feeding(), "with the bench's APC feeding its circuit")
assert(t.network_feed(5, 1, "power", "environment") == "l1", "which reaches the machine's own tile")

t.click(p, 5, 1, assert(t.target_at(p, 5, 1, "thermomachine")))
t.tick()
assert(t.ui(p), "the unit answers an empty hand with its panel")

-- ---------------------------------------------------------------
-- THE TONE IS A SENTENCE ABOUT TWO NUMBERS.
--
-- Out of the crate the dial is at T20C and so is the run, so the panel
-- says neither: the gas is ON the setpoint, and a machine sitting on
-- its setpoint is idle for a reason of its own rather than stopped.
-- ---------------------------------------------------------------
near(
    ui_controls.number(ui_controls.record(thermo_live(p).target_k).value),
    T20C,
    0.01,
    "the thermostat opens at tg's T20C"
)
near(assert(conduit_matter.temperature(3, 1)), T20C, 0.5, "and the run opens there too")
assert(pipe_tone(p) == "idle", "so the panel says the gas is on the dial")
assert(
    ui_controls.record(thermo_live(p).powered).value == true,
    "and that the mains are behind it"
)

-- Dial well above the gas and the tone flips before a single joule
-- moves: this is the setpoint's side of the comparison changing, not
-- the machine's.
ui_controls.set(p, "target_k", 500)
t.tick()
assert(pipe_tone(p) == "off", "the gas is under the dial, and the panel says so")
near(assert(conduit_matter.temperature(3, 1)), T20C, 0.5, "with nothing switched on and nothing moved")

ui_controls.toggle(p, "on")
t.run_ticks(2)
assert(assert(t.structure_at(5, 1)).state == "running", "now it is running")

t.run_seconds(14)
local climbed = assert(conduit_matter.temperature(3, 1))
assert(climbed > T20C + 100.0, "and heating takes the charged run most of the way: " .. climbed)
assert(climbed < 500.0 - 5.0, "though not all of it -- the job is not finished: " .. climbed)
assert(pipe_tone(p) == "off", "so the gas is still under the dial")

-- ...and now the dial goes UNDER the gas, which is the third tone and
-- the one that only a machine that heats AND cools can ever show.
ui_controls.set(p, "target_k", 300)
t.tick()
assert(pipe_tone(p) == "on", "the gas is over the dial now, and only the dial moved")
near(
    gauge_pct(p),
    (300.0 - 73.15) / 500.0 * 100.0,
    1e-9,
    "with the needle at the new setting's place"
)

-- ---------------------------------------------------------------
-- AND THE STATION STOPS PAYING, MID-JOB.
--
-- The breaker trips with well over a hundred kelvin of work still in
-- front of the machine. tg gates the pass on `on && is_operational`
-- (thermomachine.dm:172-174) and draws the picture from the same
-- question, so all three of the switch, the sprite and the gas have to
-- agree in the same tick -- and the ONE of them that must not change is
-- the switch, because nobody threw it.
-- ---------------------------------------------------------------
assert(not t.ledger_has("SegmentDeenergized"), "nothing has lost power yet")
power.remove({ { 1, 2 } }, { { 2, 2 } })

-- Tick by tick up to the electrical pass that records the loss: until
-- then the unit runs; on that tick its picture is already stopped.
local bound = 2 * 2 * t.tick_hz()
local ticks = 0
while not t.ledger_has("SegmentDeenergized") do
    assert(assert(t.structure_at(5, 1)).state == "running", "running until the pass that cuts it")
    ticks += 1
    assert(ticks <= bound, "an electrical pass records the loss")
    t.tick()
end
assert(
    assert(t.structure_at(5, 1)).state == "off",
    "drawn stopped on the very tick the loss is recorded"
)
local caught_k = assert(conduit_matter.temperature(3, 1))
local caught_j = assert(conduit_matter.energy(3, 1))
assert(
    caught_k > 300.0 + 100.0,
    "there is a real job in front of it: " .. caught_k .. " K, dialed to 300"
)
-- The adjacent tick: matter runs before power, so this is the first
-- matter phase that sees the loss, and it moves nothing.
t.tick()
near(assert(conduit_matter.temperature(3, 1)), caught_k, 1e-9, "the next tick moves no heat")
near(assert(conduit_matter.energy(3, 1)), caught_j, 1e-6, "nor any joule")
assert(not feeding(), "the APC has nothing to hand the environment class")
assert(t.network_segment(5, 1, "power", "l1").segment ~= nil, "the cable under the machine is still cable")
assert(t.network_feed(5, 1, "power", "environment") == nil, "but nothing on it is carrying")
assert(
    assert(t.structure_at(5, 1)).state == "off",
    "and the unit is drawn stopped, which is `on && is_operational` picking the picture"
)

-- Let the open panel's periodic revalidation (0.9 s) push the dead-supply
-- readout while checking that zero joules move during the immediate
-- post-cut window.
t.run_seconds(2)
near(
    assert(conduit_matter.temperature(3, 1)),
    caught_k,
    1e-9,
    "immediate post-cut window: the gas has not moved"
)
near(assert(conduit_matter.energy(3, 1)), caught_j, 1e-6, "and neither has its joule book")
assert(
    ui_controls.record(thermo_live(p).on).value == true,
    "while the switch is exactly where the engineer left it"
)
assert(
    ui_controls.record(thermo_live(p).powered).value == false,
    "the panel says which of the two it is"
)
near(
    ui_controls.number(ui_controls.record(thermo_live(p).target_k).value),
    300.0,
    1e-9,
    "and the thermostat kept its setting through the fault"
)

-- The gas is left standing precisely where the last fed pass put it.
-- Not "roughly": an unpowered thermomachine is not a slow one, and a
-- run coasting a tenth of a kelvin a minute would be a machine still
-- quietly drawing.
for n = 1, 6 do
    t.run_seconds(10)
    near(
        assert(conduit_matter.temperature(3, 1)),
        caught_k,
        1e-9,
        "sample " .. n .. ": the gas has not moved"
    )
    near(assert(conduit_matter.energy(3, 1)), caught_j, 1e-6, "and neither has its joule book")
end
assert(
    assert(conduit_matter.temperature(3, 1)) > 300.0 + 100.0,
    "the job it was doing is still sitting there untouched: " .. assert(conduit_matter.temperature(3, 1))
)

-- A dead machine takes orders perfectly happily -- the panel is fed by
-- the click that opened it and by nothing else. What it must not do is
-- act on them.
ui_controls.set(p, "target_k", 73.15)
t.run_ticks(2)
near(
    ui_controls.number(ui_controls.record(thermo_live(p).target_k).value),
    73.15,
    1e-9,
    "the dial goes to the stop while the grid is dark"
)
near(gauge_pct(p), 0.0, 1e-9, "and the needle with it")
assert(pipe_tone(p) == "on", "the tone still reads the two numbers it is given")
t.run_seconds(30)
near(assert(conduit_matter.temperature(3, 1)), caught_k, 1e-9, "and not one joule followed the order")

-- The switch survives being thrown while dead, too: off is a position
-- somebody chose, and a machine that came back up on its own would be
-- one that ignored the last hand on it.
ui_controls.toggle(p, "on")
t.run_ticks(2)
assert(
    ui_controls.record(thermo_live(p).on).value == false,
    "the switch went over on a dead grid"
)
assert(
    assert(t.structure_at(5, 1)).state == "off",
    "and the picture is the same either way, which is the point"
)
t.run_seconds(20)
near(
    assert(conduit_matter.temperature(3, 1)),
    caught_k,
    1e-9,
    "with the gas still exactly where the blackout left it"
)
