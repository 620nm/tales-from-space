local look = t.content_module("process/reflection_chamber_look") :: any

-- What the reflection chamber shows, reading by reading, then on real
-- chambers (lib/process/reflection_chamber_look.luau). The heating and thermal
-- rules are reflection_chamber_test.luau.

local PREFIX = "reflection_chamber_"

-- `layers` without the family name, in order: "glow_2 heat_1 needle_1".
local function short(layers: { string }): string
    local names: { string } = {}
    for _, layer in layers do
        names[#names + 1] = string.gsub(layer, PREFIX, "")
    end
    return table.concat(names, " ")
end

local function shown(reading: { [string]: any }, worn: any?): string
    return short(look.stack(look.of(reading, worn)))
end

-- ---------------------------------------------------------------------------
-- 1. Three readings, each on its own part
-- ---------------------------------------------------------------------------
local READINGS: { { state: string, watts: number, kpa: number, want: string } } = {
    { state = "standby", watts = 0, kpa = 0, want = "needle_1" },
    { state = "subcritical", watts = 6, kpa = 0, want = "glow_1 heat_1 needle_1" },
    { state = "critical", watts = 10001, kpa = 0, want = "glow_2 heat_2 needle_1" },
    { state = "overheated", watts = 100001, kpa = 0, want = "glow_3 heat_3 needle_1" },
    { state = "supercritical", watts = 1000001, kpa = 0, want = "glow_4 heat_4 needle_1" },
    -- Hard reflection in a cool chamber: the glow never follows the heat.
    { state = "subcritical", watts = 5000001, kpa = 0, want = "glow_5 heat_1 needle_1" },
    -- The needle: even steps to the 4,500 kPa rating, and no further.
    { state = "standby", watts = 0, kpa = 750, want = "needle_2" },
    { state = "standby", watts = 0, kpa = 2250, want = "needle_4" },
    { state = "standby", watts = 0, kpa = 3750, want = "needle_6" },
    { state = "standby", watts = 0, kpa = 4500, want = "needle_7" },
    { state = "standby", watts = 0, kpa = 9000, want = "needle_7" },
}
for _, case in READINGS do
    local got = shown({ state = case.state, watts = case.watts, pressure_kpa = case.kpa })
    assert(got == case.want, case.state .. " " .. case.watts .. " W " .. case.kpa .. " kPa: " .. got)
end

-- A reading resting on a limit keeps the picture it has.
local worn = look.of({ state = "subcritical", watts = 100001, pressure_kpa = 1130 })
assert(
    shown({ state = "subcritical", watts = 99000, pressure_kpa = 1120 }, worn) == "glow_3 heat_1 needle_3",
    "a dip just under a limit does not flicker"
)
assert(
    shown({ state = "subcritical", watts = 90000, pressure_kpa = 1000 }, worn) == "glow_2 heat_1 needle_2",
    "a real fall shows"
)

-- ---------------------------------------------------------------------------
-- 2. Real chambers: the light follows the glow, and nothing outlasts it
-- ---------------------------------------------------------------------------
t.world([==[(
    name: "reflection chamber looks",
    blends: {
        "mol_5": (rows: [("uf6:gas", 5.0)], temperature_k: 380.0, amount: total),
        "mol_20": (rows: [("uf6:gas", 20.0)], temperature_k: 380.0, amount: total),
        "mol_250": (rows: [("uf6:gas", 250.0)], temperature_k: 380.0, amount: total),
        "mol_300": (rows: [("uf6:gas", 300.0)], temperature_k: 380.0, amount: total),
        "mol_800": (rows: [("uf6:gas", 800.0)], temperature_k: 700.0, amount: total),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "#############",
                "#...........#",
                "#...........#",
                "#############",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (1, 1, "reflection_chamber", { "blend": "mol_5", "engaged": true }),
                (3, 1, "reflection_chamber", { "blend": "mol_20", "engaged": true }),
                (5, 1, "reflection_chamber", { "blend": "mol_250", "engaged": true }),
                (7, 1, "reflection_chamber", { "blend": "mol_300" }),
                (9, 1, "reflection_chamber", { "blend": "mol_800", "engaged": true }),
                (11, 1, "reflection_chamber", "destroyed", { "engaged": true }),
            ],
            items: [(2, 2, "screwdriver")],
        ),
    ],
    roof: [
        ".............",
        ".............",
        ".............",
        ".............",
    ],
)]==], 0)
local ui_controls = require("@helpers/ui_controls")
local p = t.join()
t.run_ticks(3)

local function wears(x: number): string
    return short(assert(t.structure_at(x, 1)).overlays)
end
local function light_at(x: number): string
    local light = assert(t.light_at(x, 1), "a chamber has a light")
    return if light.enabled then light.color else "dark"
end
local function click(x: number)
    t.click(p, x, 1, assert(t.target_at(p, x, 1, "reflection_chamber")))
    t.run_ticks(2)
end
local function expect(x: number, layers: string, light: string, why: string)
    assert(wears(x) == layers, why .. ": wears " .. wears(x))
    assert(light_at(x) == light, why .. ": light " .. light_at(x))
end

expect(1, "glow_1 heat_1 needle_1", "dark", "5 mol only shows in the slot")
expect(3, "glow_2 heat_1 needle_1", "#1B67A5", "20 mol lights the room a little")
expect(5, "glow_5 heat_1 needle_2", "#80FFFF", "250 mol lights it most")
expect(7, "needle_2", "dark", "a chamber switched off shows only its pressure")
expect(11, "", "dark", "a destroyed chamber")

-- The loop runs on; the record does not.
local function looks_recorded(): number
    return #t.ledger_rows("structure_layers_set") + #t.ledger_rows("light_changed")
end
local before = looks_recorded()
assert(before >= 5, "the first looks are on the record, got " .. before)
t.run_seconds(1.0)
expect(3, "glow_2 heat_1 needle_1", "#1B67A5", "20 mol a second on")
local quiet = 0
for _, event in { "structure_layers_set", "light_changed" } do
    for _, row in t.ledger_rows(event) do
        local at = row.pos
        if row.seq > 0 and at ~= nil and at[1] == 3 then
            quiet += 1
        end
    end
end
assert(quiet == 2, "one stack and one light for a look that never changed, got " .. quiet)

-- Switched off, the glow, the pips and the light go; the needle stays. Then
-- opened, everything goes.
click(3)
ui_controls.script_action(p, "toggle_power")
t.run_seconds(0.5)
expect(3, "needle_1", "dark", "switched off")
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "screwdriver")))
t.run_ticks(2)
click(3)
assert(assert(t.structure_at(3, 1)).sprite == PREFIX .. "open", "the open picture")
expect(3, "", "dark", "opened")
click(3)
t.run_seconds(0.5)
expect(3, "needle_1", "dark", "shut again")

-- A bursting chamber goes dark in the tick it breaks.
assert(light_at(9) == "#80FFFF", "800 mol shines until it bursts")
for _ = 1, 600 do
    if assert(t.structure_at(9, 1)).state == "broken" then
        break
    end
    t.tick()
end
assert(assert(t.structure_at(9, 1)).state == "broken", "800 mol bursts")
t.run_ticks(1)
expect(9, "", "dark", "broken")
