local ignition_room = require("@helpers/ignition_room")

-- A burner lights leaking oxygen on an open deck under the 200 K methane
-- sky. Bare ice would absorb the flame's heat. The plated tile heats up,
-- then cools as the sky carries off the plume without leaving dry ice.
local SPARK_X, SPARK_Y = 3, 2
-- One tile's worth of habitat oxygen (tests/helpers/ignition_room.luau).
local LEAK_O2_MOL = ignition_room.AIR_O2
-- Then the leak keeps coming while the fire burns: 8 mol/s for 20 s.
local LEAK_STEP_S = 0.25
local LEAK_MOL_PER_STEP = 2.0
local LEAK_SECONDS = 20
local CO2_FLOOR_MOL = 0.01
local ROWS = { ".......", ".......", ".......", ".......", "......." }

local SKY_ROWS = { "ooooooo", "ooooooo", "ooooooo", "ooooooo", "ooooooo" }
local quoted: { string } = {}
local sky_quoted: { string } = {}
for _, row in ROWS do
    quoted[#quoted + 1] = string.format("%q", row)
end
for _, row in SKY_ROWS do
    sky_quoted[#sky_quoted + 1] = string.format("%q", row)
end
t.world(
    string.format(
        [==[(
    name: "methane plume",
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: {
        '.': (
            composition: (components: [(component: "station_base"), (component: "floor_tiles")]),
        ),
        'o': (composition: (substrate: Open)),
    },
    levels: [
        (
            rows: [%s],
            structures: [(2, 2, "player_spawn")],
            items: [(3, 2, "burner")],
        ),
        (
            rows: [%s],
            structures: [],
        ),
    ],
)]==],
        table.concat(quoted, ", "),
        table.concat(sky_quoted, ", ")
    ),
    0,
    "free_build"
)
assert(t.environment().id == "cryo_hydrocarbon", "the cold methane sky: " .. t.environment().id)
t.set_round_flag("lunatic/tfs:breathing", false)
local p = t.join()
t.run_ticks(4)

local function plume_co2_mol(): number
    local total = 0.0
    for level = 0, 1 do
        local gas = assert(t.room_gas(SPARK_X, SPARK_Y, level))
        total += gas.co2 or 0
    end
    return total
end

local function check_no_dry_ice(): ()
    for level = 0, 1 do
        for y = 0, #ROWS - 1 do
            for x = 0, #ROWS[1] - 1 do
                local solid = assert(t.room_solid(x, y, level))
                assert((solid.co2 or 0) == 0, ("dry ice at (%d, %d, %d)"):format(x, y, level))
            end
        end
    end
end

local function methane_fire_rows(): number
    local n = 0
    for _, row in t.ledger_rows("IgnitionAt") do
        local rule = row.rule
        if type(rule) == "string" and string.find(rule, "methane_fire", 1, true) ~= nil then
            n += 1
        end
    end
    return n
end

local sky_k = assert(t.room_temperature(SPARK_X, SPARK_Y))
assert(math.abs(sky_k - 200.0) < 1.0, ("the ground stands at the sky's 200 K: %.2f"):format(sky_k))
local initial = assert(t.room_gas(SPARK_X, SPARK_Y, 0))
assert((initial.methane or 0) > 1.0, "the sky's methane is over the tile")

-- No oxygen, no fire: the lib declines the click and writes no latch.
ignition_room.take_lit_burner(p, SPARK_X, SPARK_Y)
ignition_room.touch(p, SPARK_X, SPARK_Y)
t.run_seconds(2)
assert(#ignition_room.latch_rows() == 0, "methane air alone does not take the latch")

-- The leak, then the same click.
local co2_before = plume_co2_mol()
assert(t.foul_room(SPARK_X, SPARK_Y, "o2", LEAK_O2_MOL), "habitat oxygen leaks onto the tile")
t.tick()
ignition_room.touch(p, SPARK_X, SPARK_Y)
local peak_k = sky_k
local function leak_and_watch(): ()
    t.foul_room(SPARK_X, SPARK_Y, "o2", LEAK_MOL_PER_STEP)
    peak_k = math.max(peak_k, t.room_temperature(SPARK_X, SPARK_Y) or 0.0)
end
local lit = ignition_room.run_until(30, LEAK_STEP_S, function()
    leak_and_watch()
    return methane_fire_rows() > 0
end)
assert(lit ~= nil, "the plume lit as a methane fire")
t.use_self(p) -- snuffed: the leak is the only thing left to burn
local peak_co2 = co2_before
ignition_room.run_until(LEAK_SECONDS, LEAK_STEP_S, function()
    leak_and_watch()
    peak_co2 = math.max(peak_co2, plume_co2_mol())
    return false
end)
assert(peak_k > sky_k + 31.0, ("the flame heats the tile past the sky: peak %.1f K"):format(peak_k))
assert(peak_co2 - co2_before > CO2_FLOOR_MOL, ("the plume carries gaseous CO2: %.4f mol"):format(peak_co2))
check_no_dry_ice()

local cooled = ignition_room.run_until(600, 5, function()
    return math.abs(assert(t.room_temperature(SPARK_X, SPARK_Y)) - sky_k) < 6.0
end)
assert(cooled ~= nil, "the sky cools the burnt tile back down")
check_no_dry_ice()
