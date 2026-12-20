-- Wading, swimming, drowning, viscosity and standing height
-- (content/lib/wading.luau, content/bodies/human.luau).
-- A 1.5 m pool meets the raised sand rim. A standing crewman's head stays
-- above the water and lying submerges it. A fall below the shoreline into
-- a full 3 m basin submerges even a standing crewman.
t.world(
    [==[(
    name: "wading",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        '.': (composition: ()),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###########",
                "..........#",
                "###########",
            ],
            structures: [(0, 1, "player_spawn")],
            solid: [
                (0, 1, StepOf("half", Blend("sand_ground"))), (1, 1, StepOf("half", Blend("sand_ground"))),
                (2, 1, StepOf("half", Blend("sand_ground"))), (3, 1, StepOf("half", Blend("sand_ground"))),
            ],
            painted: [
                (4, 1, "pool"), (5, 1, "pool"), (6, 1, "pool"), (7, 1, "pool"), (8, 1, "pool"), (9, 1, "pool"),
            ],
        ),
    ],
    roof: [
        "###########",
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

local FIRST_WATER_X = 4
local LAST_X = 9
local BASE_MS = 200 -- content/bodies/human.luau `pace`
local WADE_S = 0.1
local SWIM_S = 0.8

local function ticks_for(ms: number): number
    return math.ceil(ms * t.tick_hz() / 1000 - 1e-9)
end

-- Settlement rounds the base cooldown plus the band's add once.
local function step_ticks(add_s: number): number
    return math.floor(ticks_for(BASE_MS) + add_s * t.tick_hz() + 0.5)
end

local function oxy(p: number): number
    return (assert(t.body(p)).oxy :: number?) or 0
end

local function water_liters(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    return if liquid then liquid.water or 0 else 0
end

local p = t.join()
t.run_ticks(4)
local start_x = t.pos(p)
assert(start_x == 0, "the crewman starts on the sand, at " .. start_x)

-- Hold east every tick; each landing's tick and the column it left.
local landings: { { tick: number, from: number } } = {}
local x = start_x
for tick = 1, 40 * step_ticks(SWIM_S) do
    if x >= LAST_X then
        break
    end
    t.move(p, "east")
    t.tick()
    local now = t.pos(p)
    if now ~= x then
        landings[#landings + 1] = { tick = tick, from = x }
        x = now
    end
end
assert(x == LAST_X, "the crewman crossed the pool, reached " .. x)

-- A step's cooldown is the gap to the next landing, priced by the tile it left.
assert(#landings == LAST_X, "one landing per column, got " .. #landings)
for i = 1, #landings - 1 do
    local from = landings[i].from
    local gap = landings[i + 1].tick - landings[i].tick
    local want = step_ticks(if from >= FIRST_WATER_X then SWIM_S else 0)
    assert(gap == want, `a step off column {from} takes {want} ticks, took {gap}`)
end
assert(step_ticks(0) < step_ticks(WADE_S) and step_ticks(WADE_S) < step_ticks(SWIM_S), "deeper is slower")

-- The sill holds the water below standing head height and above lying height.
assert(water_liters(FIRST_WATER_X - 1, 1) < 1, "the raised sand stays dry")
local pool_liters = water_liters(LAST_X, 1)
assert(math.abs(pool_liters - 1500) < 50, "the pool holds about 1.5 m of water, got " .. pool_liters .. " L")
assert(t.seen(p).height_m == 2.0, "standing human height is 2.0 m, got " .. tostring(t.seen(p).height_m))
t.run_seconds(12)
assert(oxy(p) == 0, "a crewman standing in deep water does not drown, oxy " .. oxy(p))

local function lie(down: boolean): ()
    t.rest(p, down)
    t.run_ticks(2)
    local posture = assert(t.body(p)).posture
    assert((posture == "lying") == down, "resting sets his posture, " .. tostring(posture))
    local want_height = if down then 0.5 else 2.0
    local got_height = t.seen(p).height_m
    assert(got_height == want_height, `posture {posture} height is {want_height} m, got {tostring(got_height)}`)
end

-- Hold one direction, letting the ledge climb complete when returning to sand.
local function walk_to(goal: number): number
    local dir = if goal > t.pos(p) then "east" else "west"
    for ticks = 0, 40 * step_ticks(SWIM_S) do
        if t.pos(p) == goal then
            return ticks
        end
        t.move(p, dir)
        t.tick()
    end
    error(`the crewman walked to column {goal}, reached {t.pos(p)}`)
end

-- Lying down in it, he drowns: two swim passes put at least 20 oxy on him.
lie(true)
t.run_seconds(11)
local drowned = oxy(p)
assert(drowned >= 15, "lying in deep water drowns, oxy " .. drowned)

-- Out on the sand the pass ends: lying there two passes long adds nothing.
lie(false)
walk_to(0)
lie(true)
t.run_seconds(11)
assert(oxy(p) <= drowned, `lying on dry sand does not drown, oxy {drowned} -> {oxy(p)}`)

-- Leave and re-enter before the old pass is due. The climb takes 2 s, so
-- start it after a short wait. Lying down crosses the old deadline while
-- the new timer still has time left.
lie(false)
walk_to(FIRST_WATER_X)
local before_reset = oxy(p)
t.run_seconds(1)
local exit_ticks = walk_to(FIRST_WATER_X - 1)
local reentry_ticks = walk_to(FIRST_WATER_X)
lie(true)
local hz = t.tick_hz()
local elapsed_ticks = hz + exit_ticks + reentry_ticks + 2
assert(elapsed_ticks < 5 * hz and elapsed_ticks + 3.5 * hz > 5 * hz, "the next wait crosses the old deadline")
t.run_seconds(3.5)
assert(
    oxy(p) <= before_reset,
    `re-entering deep water resets the 5 s swim timer, oxy {before_reset} -> {oxy(p)}`
)
t.run_seconds(3)
assert(oxy(p) >= before_reset + 5, `fresh 5 s timer fires after re-entry, oxy {before_reset} -> {oxy(p)}`)

-- On internals he lies in the pool and breathes (swimming_tile.dm:164).
local function bottle_row(): number
    for index, id in t.stored(p, "back") do
        if id == "emergency_tank.oxygen" then
            return index
        end
    end
    error("the crewman carries a pocket oxygen tank")
end

-- Lost breaths from the previous swim pass can last 16 s. Recover on the
-- sand so the tank check starts with functioning lungs.
lie(false)
walk_to(0)
t.run_seconds(16)
assert((t.capacity(p, "breathing") or 0) > 0, "breathing recovered on the sand")
assert(t.worn(p).mask == "breath_mask", "the crewman wears his breathing mask")
t.take_from(p, "back", bottle_row())
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
assert(assert(t.vitals(p)).tank ~= nil, "the valve is open")
walk_to(LAST_X)
lie(true)
local tanked = oxy(p)
local tank_before = assert(assert(t.vitals(p)).tank, "internals stay open after entering the pool")
local strokes_before = #t.ledger_rows("bellows_stroked")
t.run_seconds(11)
local tank_after = assert(assert(t.vitals(p)).tank, "internals stay open throughout the swim")
assert(
    #t.ledger_rows("bellows_stroked") > strokes_before and tank_after > 0 and tank_after < tank_before,
    `a breath draws from the active tank, {tank_before} -> {tank_after} kPa`
)
assert(oxy(p) <= tanked, `internals keep him from drowning, oxy {tanked} -> {oxy(p)}`)

-- Letting go of the bottle shuts it, and the running pass drowns him: past
-- tg's 50 he passes out (OXYLOSS_PASSOUT_THRESHOLD, mobs.dm:14).
t.drop(p)
t.run_ticks(2)
assert(assert(t.vitals(p)).tank == nil, "dropping the bottle shuts it")
t.run_seconds(11)
-- A breath that lands between passes takes some back, so one pass net.
assert(oxy(p) >= tanked + 5, `without internals he drowns again, oxy {tanked} -> {oxy(p)}`)
t.run_seconds(30)
assert(oxy(p) >= 50, "and keeps drowning, oxy " .. oxy(p))
assert(not assert(t.body(p)).controllable, "until he passes out")

-- The shoreline opens into a full carved basin. A step falls to level -1 and
-- starts the swim pass, which drowns even the standing diver in 3 m of water.
t.world(
    [==[(
    name: "wading fall",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: { '.': (composition: ()) },
    ground: (legend: { '~': (liquid: Some("sea_water")) }, rows: ["....", ".~..", "...."]),
    levels: [
        (
            rows: [
                "....",
                "....",
                "....",
            ],
            structures: [(0, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)

-- Isolate damage from the swim pass from low oxygen in the fully flooded cell.
t.set_round_flag("lunatic/tfs:breathing", false)
local diver = t.join()
t.run_ticks(4)
local basin_liters = assert(t.tile()).cell_volume_m3 * 1000
local lower_liters = assert(t.room_liquid(1, 1, -1)).water or 0
local upper_liters = assert(t.room_liquid(1, 1, 0)).water or 0
assert(math.abs(lower_liters - basin_liters) < 1, `the lower cell is full, got {lower_liters} L of {basin_liters} L`)
assert(upper_liters < 1, `the opening above the basin is dry, got {upper_liters} L`)
t.move(diver, "east")
t.run_seconds(3)
local falls = t.ledger_rows("level_changed")
assert(#falls == 1, "the diver changed level once, got " .. #falls .. " rows")
local fall = falls[1]
assert(fall.via == "fall" and fall.levels == 1, "the diver fell one level")
local left = assert(fall.pos)
local destination = fall.to
assert(type(destination) == "table", "the fall names its destination")
local landed = destination :: { number }
assert(left[3] == 0 and landed[3] == -1, "the fall goes from the shoreline to level -1")
local fall_landings = t.ledger_rows("physical_motion_landed")
assert(#fall_landings == 1, "the diver settled on the basin floor")
local swim_timer: SpecLedgerRow? = nil
for _, row in t.ledger_rows("timer_scheduled") do
    if row.timer == "lunatic/tfs:wading_swim" then
        swim_timer = row
        break
    end
end
assert(swim_timer ~= nil, "landing starts a swim timer")
assert(swim_timer.tick == fall_landings[1].tick and swim_timer.delay_ms == 5000, "landing starts a 5 s swim timer")
local dx, dy = t.pos(diver)
assert(dx == 1 and dy == 1, `the diver lands below the opening, at ({dx}, {dy})`)
assert(t.seen(diver).height_m == 2.0, "the diver stands after landing")
assert(oxy(diver) == 0, "no oxygen loss before the first swim pass")
t.run_seconds(8)
assert(oxy(diver) >= 15, "a fall into water over his head starts drowning, oxy " .. oxy(diver))
t.set_round_flag("lunatic/tfs:breathing", true)

-- Wading applies on flooded decks (no ground material) and scales with liquid
-- viscosity: < 0.2 m stays dry pace, 0.5 m water wades slower, and 0.5 m
-- syrupy sulfuric acid (24 mPa*s) matches the viscosity curve exactly.
local function measure_deck_corridor(blend_name: string?): number
    local painted = if blend_name ~= nil
        then `(1, 1, "{blend_name}"), (2, 1, "{blend_name}"), (3, 1, "{blend_name}"), (4, 1, "{blend_name}")`
        else ""
    t.world(
        `(\n`
            .. `    name: "deck wading",\n`
            .. `    needs: ["gravity"],\n`
            .. `    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),\n`
            .. `    legend: \{\n`
            .. `        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),\n`
            .. `        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),\n`
            .. `    \},\n`
            .. `    levels: [(\n`
            .. `        rows: ["######", "#....#", "######"],\n`
            .. `        painted: [{painted}],\n`
            .. `        structures: [(1, 1, "player_spawn")],\n`
            .. `    )],\n`
            .. `    roof: ["......", "......", "......"],\n`
            .. `    blends: \{\n`
            .. `        "water_shallow": (rows: [("water", 8326.27), ("o2", 26.191311343596351), ("n2", 98.52921886400532)], temperature_k: 293.15, amount: total),\n`
            .. `        "water_half_m": (rows: [("water", 27754.22), ("o2", 26.191311343596351), ("n2", 98.52921886400532)], temperature_k: 293.15, amount: total),\n`
            .. `        "syrup_half_m": (rows: [("sulfuric_acid", 9329.12), ("o2", 26.191311343596351), ("n2", 98.52921886400532)], temperature_k: 293.15, amount: total),\n`
            .. `    \},\n`
            .. `)`,
        0,
        "free_build"
    )
    local walker = t.join()
    t.run_ticks(4)
    local x0 = t.pos(walker)
    assert(x0 == 1, "starts at x=1, got " .. x0)
    local ticks: { number } = {}
    local cur = x0
    for tick = 1, 10 * step_ticks(SWIM_S) do
        if cur >= 4 then
            break
        end
        t.move(walker, "east")
        t.tick()
        local now = t.pos(walker)
        if now ~= cur then
            ticks[#ticks + 1] = tick
            cur = now
        end
    end
    assert(#ticks == 3, `expected 3 steps across corridor, got {#ticks}`)
    return ticks[3] - ticks[2]
end

local dry_deck_gap = measure_deck_corridor(nil)
local shallow_deck_gap = measure_deck_corridor("water_shallow")
local water_deck_gap = measure_deck_corridor("water_half_m")
local syrup_deck_gap = measure_deck_corridor("syrup_half_m")
assert(dry_deck_gap == step_ticks(0), `dry deck gap {dry_deck_gap} ~= {step_ticks(0)}`)
assert(
    shallow_deck_gap == step_ticks(0),
    `shallow 0.15 m puddle must stay dry pace: {shallow_deck_gap} ~= {step_ticks(0)}`
)
assert(
    water_deck_gap == step_ticks(WADE_S),
    `flooded deck water gap {water_deck_gap} ~= {step_ticks(WADE_S)}`
)
local syrup_scale = math.clamp(1.0 + 0.38 * math.log(24.0 / 1.002), 0.75, 4.0)
local want_syrup = step_ticks(WADE_S * syrup_scale)
assert(
    syrup_deck_gap == want_syrup,
    `syrup gap {syrup_deck_gap} ~= expected viscosity ticks {want_syrup}`
)

-- Deeply flooded deck (2.5 m > human 2.0 m standing height): a crewman who
-- never steps starts drowning via mob.life under gravity, but floating liquid
-- in zero gravity does not drown.
local function check_deep_deck_drowning(gravity_m_s2: number, expect_drown: boolean): ()
    local env = if gravity_m_s2 > 0
        then `environment: (kind: Exact(terrestrial), gravity_m_s2: Exact({gravity_m_s2}), surface_temperature_k: Exact(293.15)),`
        else `environment: (kind: Exact(space), gravity_m_s2: Exact(0.0), surface_temperature_k: Exact(293.15)),`
    t.world(
        `(\n`
            .. `    name: "deep deck drowning",\n`
            .. `    {env}\n`
            .. `    legend: \{\n`
            .. `        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),\n`
            .. `        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),\n`
            .. `    \},\n`
            .. `    levels: [(\n`
            .. `        rows: ["###", "#.#", "###"],\n`
            .. `        painted: [(1, 1, "flooded_2_5m")],\n`
            .. `        structures: [(1, 1, "player_spawn")],\n`
            .. `    )],\n`
            .. `    roof: ["...", "...", "..."],\n`
            .. `    blends: \{\n`
            .. `        "flooded_2_5m": (rows: [("water", 138771.1), ("o2", 5.24), ("n2", 19.71)], temperature_k: 293.15, amount: total),\n`
            .. `    \},\n`
            .. `)`,
        0,
        "free_build"
    )
    local occupant = t.join()
    t.run_seconds(14)
    local got_oxy = oxy(occupant)
    if expect_drown then
        assert(got_oxy >= 15, `standing in 2.5 m flooded deck drowns in place, oxy {got_oxy}`)
    else
        assert(got_oxy == 0, `floating liquid in zero gravity must not drown, oxy {got_oxy}`)
    end
end

check_deep_deck_drowning(9.80665, true)
check_deep_deck_drowning(0.0, false)
