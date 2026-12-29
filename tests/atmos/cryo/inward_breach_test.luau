-- A breached station admits the upper air. Track only the scrubber's take,
-- keeping the operator's lungs out of the gas balance as in room_devices_test.
local atmos_cell = require("@helpers/atmos_cell")
local window = require("@helpers/scrubber_window")

t.set_round_flag("lunatic/tfs:breathing", false)
t.world(
    [==[(
    name: "Inward breach",
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: {
        ' ': (composition: ()),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["  #####", "  #...#", "  #####"],
            painted: [(3, 1, "breathable_air"), (4, 1, "breathable_air"), (5, 1, "breathable_air")],
            structures: [
                (3, 1, "player_spawn"), (3, 1, "apn"), (5, 1, "generator"),
                (4, 1, "air_scrubber", "off", { "pipe": "east", "whole_air": false, "floor_kpa": 0.0 }),
            ],
            conduits: [
                (x: 5, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
        (rows: ["  .....", "  .....", "  ....."]),
    ],
    blends: {
        "breathable_air": (rows: [("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    0,
    "free_build"
)

local function partial_pa(x: number, gas: string): number
    local moles = assert(t.room_gas(x, 1))[gas] or 0
    return moles * atmos_cell.R_GAS * assert(t.room_temperature(x, 1)) / atmos_cell.CELL_VOLUME_M3
end

local function room_moles(gas: string): number
    local total = 0
    for x = 3, 5 do
        total += assert(t.room_gas(x, 1))[gas] or 0
    end
    return total
end

t.tick()
assert(math.abs(assert(t.room_pressure(1, 1)) - 150) < 0.5, "the opening faces the 150 kPa sky")
assert(math.abs(partial_pa(1, "hcn") - 200) < 1 and math.abs(partial_pa(1, "methane") - 7500) < 10)
assert(math.abs(assert(t.room_pressure(4, 1)) - 101.325) < 1 and partial_pa(4, "o2") > 20000)
assert(room_moles("hcn") == 0 and room_moles("methane") == 0, "the room starts clean")

assert(t.set_composition(2, 1, "floor", 0), "the west wall comes down")
t.run_seconds(6)
assert(assert(t.room_pressure(4, 1)) > 110, "the room pressurizes from outside")
local poison_pa = partial_pa(4, "hcn")
assert(poison_pa > 10 and partial_pa(4, "methane") > 375, `the breach admits a harmful {poison_pa} Pa of HCN`)
assert(t.set_composition(2, 1, "wall", 0), "the west wall is sealed again")
t.tick()
local player = t.join()
t.tick()
t.click(player, 4, 1, assert(t.target_at(player, 4, 1, "air_scrubber")))
t.tick()
window.press(player, "filter", "hcn")
window.press(player, "service", "5")
window.set(player, "rate_lps", 200)
assert(window.value(player, "on") == false, "the fan is off until the repair")

local admitted = room_moles("hcn")
local oxygen = room_moles("o2")
local pipe = assert(t.conduit_instance(5, 1, "pipe", "l2", 0))
local waste = t.conduit_gas(5, 1, pipe, 0)
assert((if waste then waste.hcn or 0 else 0) == 0, "the idle scrubber has taken nothing")
window.press(player, "on")
t.run_seconds(120)

local captured = assert(t.conduit_gas(5, 1, pipe, 0)).hcn or 0
assert(captured > 0.99 * admitted, `the waste line holds {captured} of {admitted} mol of HCN`)
assert(oxygen > 0 and math.abs(room_moles("o2") - oxygen) < 0.001, "the scrubber leaves the oxygen")
for x = 3, 5 do
    -- The pack's breath-heal threshold is 10 Pa at room temperature (hcn.luau).
    local remaining = partial_pa(x, "hcn")
    assert(remaining < 1, `only {remaining} Pa of HCN remains at {x},1`)
    assert(assert(t.room_pressure(x, 1)) > 85, "the fan leaves the room pressurized")
end
