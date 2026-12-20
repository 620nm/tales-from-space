local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")

-- Placed atmos dials (`temperature`, `rate_lps`, `overclocked`) plus the
-- thermal-equalization, hot-to-cool pressure relief, and solid-thawing
-- contracts they rely on.

local function near(a: number?, b: number?, slack: number, what: string): ()
    assert(a ~= nil and b ~= nil, what .. ": both readings present")
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function sum_gas(gas: { [string]: number }?): number
    if gas == nil then
        return 0.0
    end
    local total = 0.0
    for _, amount in gas do
        total += amount
    end
    return total
end

-- ---------------------------------------------------------------
-- 1. PASSIVE VENT EQUALIZES TEMPERATURE AND COMPOSITION AT EQUAL
--    MOLAR DENSITY (tg's `gas_mixture.equalize`).
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "passive vent thermal equalize",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: [
            "#####",
            "#...#",
            "#####",
        ],
        conduits: [
            (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("hot_n2")),
            (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("hot_n2")),
        ],
        structures: [
            (2, 1, "player_spawn"),
            (3, 1, "passive_vent", { "pipe": "west" }),
        ],
    )],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
    blends: {
        // Same molar density (~41.58 mol/m3) as 101.325 kPa room air at 293.15 K,
        // but 600 K hotter and pure N2 so both temperature and O2 mix across the vent.
        "hot_n2": (rows: [("n2", 41.58)], temperature_k: 900.0, amount: per_m3),
    },
)]==],
    7,
    "free_build"
)
t.set_environment({ sink_k = 293.15, insolation = 0 })
t.tick()

local before_total = sum_gas(conduit_matter.gas(1, 1))
    + sum_gas(t.room_gas(1, 1))
    + sum_gas(t.room_gas(2, 1))
    + sum_gas(t.room_gas(3, 1))

t.run_seconds(3)

local pipe_k = assert(conduit_matter.temperature(1, 1))
local tile_k = assert(t.room_temperature(3, 1))
near(pipe_k, tile_k, 2.0, "passive vent equalizes pipe and tile temperature")
assert(tile_k > 300.0 and pipe_k < 400.0, "hot pipe warmed the room at equal molar density: " .. tile_k)
local pipe_gas = assert(conduit_matter.gas(1, 1))
assert((pipe_gas.o2 or 0.0) > 0.1, "room O2 mixed into the pure-N2 pipe")

local after_total = sum_gas(conduit_matter.gas(1, 1))
    + sum_gas(t.room_gas(1, 1))
    + sum_gas(t.room_gas(2, 1))
    + sum_gas(t.room_gas(3, 1))
near(after_total, before_total, 0.05, "moles conserved across passive vent equalization")

-- ---------------------------------------------------------------
-- 2. PLACED `temperature` ON `temperature_gate` + HOT-TO-COOL RELIEF.
--    Input is hotter and higher pressure (~599 kPa @ 900 K, 80 mol/m3)
--    than output (~341 kPa @ 293.15 K, 140 mol/m3) even though output
--    is denser (1.75x): relief must still flow from hot to cool once
--    the placed `temperature` threshold (500 K, inverted) admits it.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "placed temperature gate and relief",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [(
        rows: [
            "########",
            "#......#",
            "#.....g#",
            "########",
        ],
        conduits: [
            (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("hot_in")),
            (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("hot_in")),
            (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("cool_out")),
            (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("cool_out")),
            (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
        structures: [
            (3, 2, "player_spawn"),
            (1, 2, "apc"),
            (3, 1, "temperature_gate", { "dir": "east", "on": true, "inverted": true, "temperature": 500.0 }),
        ],
    )],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
    blends: {
        "hot_in": (rows: [("n2", 80.0)], temperature_k: 900.0, amount: per_m3),
        "cool_out": (rows: [("n2", 140.0)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    7,
    "free_build"
)
local gate_p = t.join()
t.tick()

local out_before_kpa = assert(conduit_matter.pressure(5, 1))
local in_before_kpa = assert(conduit_matter.pressure(1, 1))
assert(in_before_kpa > out_before_kpa, "hot input opens at higher pressure than denser cool output")

t.click(gate_p, 3, 1, assert(t.target_at(gate_p, 3, 1, "temperature_gate")))
t.tick()
local gate_live = ui_controls.live(ui_controls.record(assert(t.ui(gate_p))))
near(
    ui_controls.number(ui_controls.record(gate_live.target_k).value),
    500.0,
    0.01,
    "placed temperature prop boots on temperature_gate"
)

t.run_seconds(3)
assert(
    assert(conduit_matter.pressure(5, 1)) > out_before_kpa + 5.0,
    "hot high-pressure pipe relieves into cooler denser pipe"
)
assert(
    assert(conduit_matter.temperature(5, 1)) > 300.0,
    "and carries hot gas across"
)

-- ---------------------------------------------------------------
-- 3. PLACED `temperature` ON `thermomachine` THAWS FROZEN SOLID UF6,
--    AND PLACED `rate_lps` + `overclocked` ON `volume_pump` / `air_injector`.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "placed dials and solid thaw",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [(
        rows: [
            "##########",
            "#........#",
            "#........#",
            "#........#",
            "#.......g#",
            "##########",
        ],
        conduits: [
            // Row 1 west: frozen solid UF6 line + thermomachine placed at 550 K
            (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("frozen_uf6")),
            (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("frozen_uf6")),
            // Row 1 east (isolated by gap x=4..5): dedicated air_injector supply at 150 L/s
            (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("high_n2")),
            (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("high_n2")),
            // Row 3 (separated by walkway row 2): overclocked volume_pump pushing into sealed >9000 kPa outlet
            (x: 1, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("high_n2")),
            (x: 2, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("high_n2")),
            (x: 4, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("over_9000_n2")),
            (x: 5, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("over_9000_n2")),
            // Power grid covering all three machines
            (x: 1, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 1, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 3, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 5, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 6, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 7, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 8, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
        structures: [
            (4, 4, "player_spawn"),
            (1, 4, "apc"),
            (3, 1, "thermomachine", { "on": true, "temperature": 550.0 }),
            (3, 3, "volume_pump", { "dir": "east", "on": true, "rate_lps": 100.0, "overclocked": true }),
            (8, 1, "air_injector", { "pipe": "west", "on": true, "rate_lps": 150.0 }),
        ],
    )],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
    ],
    blends: {
        "frozen_uf6": (rows: [("uf6", 120.0)], temperature_k: 200.0, amount: per_m3),
        "high_n2": (rows: [("n2", 2000.0)], temperature_k: 293.15, amount: per_m3),
        // Two 70 L pipes + one 200 L pump port = 340 L -> >10,000 kPa sealed outlet.
        "over_9000_n2": (rows: [("n2", 10500.0)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    7,
    "free_build"
)
local dials_p = t.join()
t.tick()

-- Verify placed dials appear on each machine's live panel.
t.click(dials_p, 3, 3, assert(t.target_at(dials_p, 3, 3, "volume_pump")))
t.tick()
local vp_live = ui_controls.live(ui_controls.record(assert(t.ui(dials_p))))
near(ui_controls.number(ui_controls.record(vp_live.rate_lps).value), 100.0, 0.01, "volume_pump placed rate_lps")
assert(ui_controls.record(vp_live.overclocked).value == true, "volume_pump placed overclocked")
t.ui_close(dials_p)
t.tick()

-- Walk to (7, 2) to read air_injector panel at (8, 1).
for _ = 1, 3 do
    t.move(dials_p, "east")
    t.run_ticks(5)
end
for _ = 1, 2 do
    t.move(dials_p, "north")
    t.run_ticks(5)
end
t.click(dials_p, 8, 1, assert(t.target_at(dials_p, 8, 1, "air_injector")))
t.tick()
local inj_live = ui_controls.live(ui_controls.record(assert(t.ui(dials_p))))
near(ui_controls.number(ui_controls.record(inj_live.rate_lps).value), 150.0, 0.01, "air_injector placed rate_lps")
t.ui_close(dials_p)

local vp_in_before = sum_gas(conduit_matter.gas(1, 3))
local vp_out_before = assert(conduit_matter.pressure(5, 3))
assert(vp_out_before > 9000.0, "sealed outlet opens above the 9000 kPa stop: " .. vp_out_before)
local inj_in_before = sum_gas(conduit_matter.gas(6, 1))
t.run_seconds(15)

-- Frozen solid UF6 pipe thawed to supercritical gas near placed 550 K target.
local thawed_k = assert(conduit_matter.temperature(1, 1))
assert(thawed_k > 500.0, "thermomachine thawed frozen solid UF6 pipe: " .. thawed_k .. " K")
local thawed_gas = conduit_matter.gas(1, 1)
local thawed_uf6 = if thawed_gas ~= nil then (thawed_gas.uf6 or 0.0) else 0.0
assert(thawed_uf6 > 10.0, "thawed UF6 vaporized back into gas phase: " .. thawed_uf6 .. " mol")

-- Overclocked volume_pump pushed into a sealed >9000 kPa outlet (rising further).
local vp_in_after = sum_gas(conduit_matter.gas(1, 3))
local vp_out_after = assert(conduit_matter.pressure(5, 3))
assert(
    vp_out_after > vp_out_before + 100.0,
    "overclocked volume_pump raised sealed >9000 kPa outlet: " .. vp_out_before .. " -> " .. vp_out_after
)
assert(
    vp_in_after < vp_in_before - 50.0,
    "and drained its input past the 9000 kPa stop: " .. vp_in_before .. " -> " .. vp_in_after
)

-- Air injector actively drained its isolated line at its placed 150 L/s rate.
local inj_in_after = sum_gas(conduit_matter.gas(6, 1))
assert(
    inj_in_after < inj_in_before - 50.0,
    "air_injector drained its dedicated supply line: " .. inj_in_before .. " -> " .. inj_in_after
)
