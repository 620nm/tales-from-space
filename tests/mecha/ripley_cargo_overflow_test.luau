local ui_controls = require("@helpers/ui_controls")

-- Verify Ripley destruction with >=9 dense crates in cargo:
-- 1. Loads 9 dense crates (more than the 8 ring-1 tiles around the mech).
-- 2. Destroys the loaded Ripley with a second Ripley's clamp.
-- 3. Confirms remote ends, wreckage spawns, zero zombie Ripley remains,
--    all 9 crates land cleanly on the deck (including radius-2 tiles),
--    and zero script errors occur.

t.world(
    [==[(
    name: "ripley cargo overflow",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###########",
                "#.........#",
                "#.........#",
                "#.........#",
                "#.........#",
                "#.........#",
                "#.........#",
                "#.........#",
                "###########",
            ],
            structures: [
                (2, 4, "player_spawn", { "jobs": "assistant" }),
                (2, 5, "player_spawn", { "jobs": "engineer" }),
                (4, 3, "crate"),
                (5, 3, "crate"),
                (6, 3, "crate"),
                (6, 4, "crate"),
                (6, 5, "crate"),
                (5, 5, "crate"),
                (4, 5, "crate"),
                (7, 3, "crate"),
                (7, 4, "crate"),
            ],
            mobs: [
                (5, 4, "ripley_mki"),
                (6, 6, "ripley_mki"),
            ],
            items: [],
        ),
    ],
    roof: [
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
    ],
)]==],
    0
)

local p = t.join("assistant")
local q = t.join("engineer")
t.run_seconds(0.5)

local function cockpit_data(player: number): ui_controls.Record
    local doc = assert(t.ui(player, "cockpit"), "cockpit document open")
    local rec = ui_controls.record(doc)
    return ui_controls.record(rec.data)
end

local function find_ripley(player: number, x: number, y: number): SpecObservedTarget
    local target = assert(
        t.target_at(player, x, y, 'name:APLU MK-I "Ripley"'),
        "ripley target at " .. x .. "," .. y
    )
    return target
end

local function load_crate(player: number, x: number, y: number): ()
    local crate = assert(t.remote_target_at(player, x, y, "crate"), "crate at " .. x .. "," .. y)
    t.remote_click(player, x, y, crate)
    t.run_seconds(1.7)
end

-- Walk p east to (4, 4) and board Ripley A at (5, 4).
t.move(p, "east")
t.run_seconds(0.4)
t.move(p, "east")
t.run_seconds(0.4)
t.click(p, 5, 4, find_ripley(p, 5, 4))
t.run_seconds(1.2)
assert(t.remote(p) ~= nil, "pilot boarded ripley A")

-- Load all 7 ring-1 crates around (5, 4).
load_crate(p, 4, 3)
load_crate(p, 5, 3)
load_crate(p, 6, 3)
load_crate(p, 6, 4)
load_crate(p, 6, 5)
load_crate(p, 5, 5)
load_crate(p, 4, 5)
assert(cockpit_data(p).cargo_count == 7, "loaded 7 crates from ring 1")

-- Step east onto freed (6, 4) and load 2 more crates (9 total).
t.remote_move(p, "east")
t.run_seconds(0.4)
load_crate(p, 7, 3)
load_crate(p, 7, 4)
assert(cockpit_data(p).cargo_count == 9, "loaded 9 crates total")

-- Walk q across cleared row 5 to (6, 5), board Ripley B at (6, 6), step north to (6, 5).
for _ = 1, 4 do
    t.move(q, "east")
    t.run_seconds(0.4)
end
t.click(q, 6, 6, find_ripley(q, 6, 6))
t.run_seconds(1.2)
assert(t.remote(q) ~= nil, "engineer boarded ripley B")
t.remote_move(q, "north")
t.run_seconds(0.4)

-- Destroy Ripley A at (6, 4) with Ripley B's hydraulic clamp.
for _ = 1, 20 do
    if t.remote(p) == nil then
        break
    end
    local target_a = t.remote_target_at(q, 6, 4, "APLU")
    if target_a == nil then
        break
    end
    t.remote_click(q, 6, 4, target_a)
    t.run_seconds(1.6)
end
t.run_seconds(2.0)

assert(t.remote(p) == nil, "destruction ended remote control")
assert(t.ui(p, "cockpit") == nil, "destruction closed cockpit")
local wreck = t.target_at(q, 6, 4, "name:ripley wreckage")
if wreck == nil then
    wreck = t.remote_target_at(q, 6, 4, "ripley wreckage")
end
assert(wreck ~= nil, "ripley_wreckage spawned after despawn")
assert(
    t.target_at(q, 6, 4, 'name:APLU MK-I "Ripley"') == nil
        and t.remote_target_at(q, 6, 4, "APLU") == nil,
    "zero zombie ripley remains at (6, 4)"
)

local total_crates = 0
local ring2_crates = 0
for y = 2, 6 do
    for x = 4, 8 do
        if t.structure_at(x, y) ~= nil then
            total_crates += 1
            if math.abs(x - 6) >= 2 or math.abs(y - 4) >= 2 then
                ring2_crates += 1
            end
        end
    end
end
assert(total_crates == 9, "all 9 dense crates landed, got " .. tostring(total_crates))
assert(ring2_crates >= 1, "at least one overflow crate landed on radius-2 ring")
assert(#t.script_errors() == 0, "no script errors in ripley_cargo_overflow_test")
