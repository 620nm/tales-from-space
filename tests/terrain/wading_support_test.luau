-- A catwalk over a pool holds a body out of the water (content/lib/wading.luau
-- `RAISED_SUPPORTS`): the pier is walked at land pace and lying on it does not
-- drown. The same depth beside it slows swimming and drowns a lying body.
--
-- Column 0 is a raised sand sill. Both rows of the pool contain 1.5 m of water
-- in columns 1–9, with a catwalk across row 1.
t.world(
    [==[(
    name: "wading_support",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        '.': (composition: ()),
        'p': (composition: (components: [(component: "catwalk")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###########",
                ".ppppppppp#",
                "..........#",
                "###########",
            ],
            structures: [(0, 1, "player_spawn")],
            solid: [(0, 1, StepOf("half", Blend("sand_ground"))), (0, 2, StepOf("half", Blend("sand_ground")))],
            painted: [
                (1, 1, "pool"), (2, 1, "pool"), (3, 1, "pool"), (4, 1, "pool"), (5, 1, "pool"),
                (6, 1, "pool"), (7, 1, "pool"), (8, 1, "pool"), (9, 1, "pool"),
                (1, 2, "pool"), (2, 2, "pool"), (3, 2, "pool"), (4, 2, "pool"), (5, 2, "pool"),
                (6, 2, "pool"), (7, 2, "pool"), (8, 2, "pool"), (9, 2, "pool"),
            ],
        ),
    ],
    roof: [
        "###########",
        "..........#",
        "..........#",
        "###########",
    ],
    blends: {
        "pool": (rows: [("water:liquid", 83263.95), ("o2", 13.096), ("n2", 49.265)], temperature_k: 293.15, amount: total),
    },
)]==],
    0,
    "free_build"
)

local LAST_X = 9
local PIER_Y = 1
local OPEN_Y = 2
local BASE_MS = 200 -- content/bodies/human.luau `pace`
local SWIM_S = 0.8

local function ticks_for(ms: number): number
    return math.ceil(ms * t.tick_hz() / 1000 - 1e-9)
end

local function step_ticks(add_s: number): number
    return math.floor(ticks_for(BASE_MS) + add_s * t.tick_hz() + 0.5)
end

local function oxy(p: number): number
    return (assert(t.body(p)).oxy :: number?) or 0
end

local p = t.join()
t.run_ticks(4)
assert(t.pos(p) == 0, "the crewman starts on the sand")

-- Hold one direction until he stands on column `goal`; the landings' ticks.
local function walk_east(): { number }
    local landings: { number } = {}
    local x = t.pos(p)
    for tick = 1, 40 * step_ticks(SWIM_S) do
        if x >= LAST_X then
            break
        end
        t.move(p, "east")
        t.tick()
        local now = t.pos(p)
        if now ~= x then
            landings[#landings + 1] = tick
            x = now
        end
    end
    assert(x == LAST_X, "the crewman reached the far end, at " .. x)
    assert(#landings == LAST_X, "one landing per column, got " .. #landings)
    return landings
end

-- Every step after the first (off the sand) leaves a pier or sea tile.
local function gaps(landings: { number }): { number }
    local out: { number } = {}
    for i = 2, #landings - 1 do
        out[#out + 1] = landings[i + 1] - landings[i]
    end
    return out
end

local function lie_for(seconds: number): number
    t.rest(p, true)
    t.run_ticks(2)
    assert(assert(t.body(p)).posture == "lying", "the crewman lies down")
    local before = oxy(p)
    t.run_seconds(seconds)
    return oxy(p) - before
end

local function assert_pool_depth(row: number): ()
    local liters = assert(t.room_liquid(LAST_X, row)).water or 0
    assert(math.abs(liters - 1500) < 50, `row {row} holds about 1.5 m of water, got {liters} L`)
end

-- The pier: land pace, and lying on it adds no oxygen loss.
for _, gap in gaps(walk_east()) do
    assert(gap == step_ticks(0), `a step off a catwalk takes {step_ticks(0)} ticks, took {gap}`)
end
assert_pool_depth(PIER_Y)
assert(lie_for(11) <= 0, "lying on a catwalk over the pool does not drown")
t.rest(p, false)
t.run_ticks(2)

-- The open pool beside it: back to the sand, one row down, and east again.
for _ = 1, 40 * step_ticks(SWIM_S) do
    if t.pos(p) == 0 then
        break
    end
    t.move(p, "west")
    t.tick()
end
assert(t.pos(p) == 0, "the crewman is back on the sand")
for _ = 1, 40 * step_ticks(SWIM_S) do
    t.move(p, "south")
    t.tick()
    local _, y = t.pos(p)
    if y == OPEN_Y then
        break
    end
end
local _, row = t.pos(p)
assert(row == OPEN_Y, "the crewman reached the open-water row")
for _, gap in gaps(walk_east()) do
    assert(gap == step_ticks(SWIM_S), `a step off open deep water takes {step_ticks(SWIM_S)} ticks, took {gap}`)
end
assert_pool_depth(OPEN_Y)
assert(lie_for(11) >= 15, "lying in open deep water drowns")
