-- Foul air: CO2 time-clock escalation, clean-air reset, plasma tox, and tank
-- shielding (content/lib/breathing.luau; tg _lungs.dm:306-380).

local ui_controls = require("@helpers/ui_controls")

local BREATH_SECS = 8
local R_GAS = 8.314462618
local CELL_VOLUME_M3 = 3.0
local ROOM_TEMP_K = 293.15

local function moles_for_kpa(kpa: number): number
    return (kpa * 1000.0) * CELL_VOLUME_M3 / (R_GAS * ROOM_TEMP_K)
end

local function oxy(p: number): number
    return ui_controls.number(t.health(p).oxy)
end

local function tox(p: number): number
    return ui_controls.number(t.health(p).tox)
end

local function breath_cost(p: number, read: (number) -> number): number
    local before = read(p)
    t.run_seconds(BREATH_SECS)
    return read(p) - before
end

-- =====================================================================
-- ONE: CO2 CLOCK ESCALATION (12 s -> +3, 30 s -> +11) AND CLEAN RESET.
-- =====================================================================
t.world(
    [==[(
    name: "co2 chamber",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.#.#.#",
                "#######",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "engineer" }),
                (3, 1, "player_spawn", { "jobs": "assistant" }),
            ],
            items: [(1, 1, "oxygen_tank")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

local foul = t.join("engineer")
local clean = t.join("assistant")
t.run_ticks(2)

-- Stage 12 kPa CO2 on top of normal 21 kPa O2 air: breathable stays safe so
-- every breath heals 5 oxy, isolating the CO2 penalty on top of -5.
t.set_health(foul, { oxy = 50 })
t.set_health(clean, { oxy = 50 })
assert(t.foul_room(1, 1, "co2", moles_for_kpa(12.0)), "CO2 staged in foul cell")

local expected = { -5.0, -5.0, -2.0, -2.0, 6.0 }
for i, want in ipairs(expected) do
    local got = breath_cost(foul, oxy)
    assert(
        math.abs(got - want) < 0.05,
        string.format("CO2 breath %d: got %.3f, wanted %.3f", i, got, want)
    )
end
assert(tox(foul) == 0.0, "CO2 costs oxy, never tox")
assert(
    math.abs(oxy(clean) - 25.0) < 0.05,
    "clean control room heals 5 per breath: " .. tostring(oxy(clean))
)

-- Open an oxygen tank for one clean breath: resets the CO2 clock to nil.
t.click(foul, 1, 1, assert(t.target_at(foul, 1, 1, "oxygen_tank")))
t.run_ticks(2)
t.use_self(foul)
t.run_ticks(2)
assert(assert(t.vitals(foul)).tank ~= nil, "internals open for a clean breath")
local clean_breath = breath_cost(foul, oxy)
assert(
    math.abs(clean_breath + 5.0) < 0.05,
    "tank breath is clean and heals 5: " .. tostring(clean_breath)
)

-- Shut the tank to breathe the CO2 room again: first two breaths are free,
-- third pays overload again.
t.use_self(foul)
t.run_ticks(2)
assert(assert(t.vitals(foul)).tank == nil, "internals shut again")
t.set_health(foul, { oxy = 50 })
for i = 1, 2 do
    local got = breath_cost(foul, oxy)
    assert(
        math.abs(got + 5.0) < 0.05,
        string.format("reset CO2 breath %d is free again: %.3f", i, got)
    )
end
local third = breath_cost(foul, oxy)
assert(
    math.abs(third + 2.0) < 0.05,
    "third breath back in CO2 pays overload again: " .. tostring(third)
)

-- =====================================================================
-- TWO: PLASMA POISONS BARE LUNGS; OPEN INTERNALS KEEP IT OUT.
-- =====================================================================
t.world(
    [==[(
    name: "plasma leak",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "engineer" }),
                (3, 1, "player_spawn", { "jobs": "assistant" }),
            ],
            items: [(3, 1, "oxygen_tank")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    11
)

local exposed = t.join("engineer")
local diver = t.join("assistant")
t.run_ticks(2)

t.click(diver, 3, 1, assert(t.target_at(diver, 3, 1, "oxygen_tank")))
t.run_ticks(2)
t.use_self(diver)
t.run_ticks(2)
assert(assert(t.vitals(diver)).tank ~= nil, "diver is on internals before the leak")

-- Stage plasma across the room well over 0.05 kPa.
assert(t.foul_room(1, 1, "plasma", moles_for_kpa(5.0)), "plasma staged at 1,1")
assert(t.foul_room(2, 1, "plasma", moles_for_kpa(5.0)), "plasma staged at 2,1")
assert(t.foul_room(3, 1, "plasma", moles_for_kpa(5.0)), "plasma staged at 3,1")

t.run_seconds(BREATH_SECS * 2)
local exposed_tox = tox(exposed)
assert(
    exposed_tox >= 2.0 and exposed_tox <= 20.0,
    "bare lungs take clamped plasma tox each breath: " .. tostring(exposed_tox)
)
assert(
    tox(diver) == 0.0,
    "an open oxygen tank keeps plasma out of the lungs: " .. tostring(tox(diver))
)
