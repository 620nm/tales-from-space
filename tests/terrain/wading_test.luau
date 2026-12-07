-- Wading, swimming, drowning, viscosity and standing height
-- (content/lib/wading.luau, content/bodies/human.luau). A step off dry sand or
-- deck costs the plan's own 200 ms; off 0.5 m shallows 0.1 s more (scaled by
-- liquid viscosity); off 1.5 m deep water 0.8 s more. A standing crewman keeps
-- his head out at 1.5 m (`height_m = 2.0`) and drowns when lying (`0.5 m`) or
-- fully over his head (`>= 2.0 m`), unless on internals. Leaving deep water
-- cancels the swim timer immediately; weightless liquid neither slows nor
-- drowns; falling or flooding in place starts the pass.
--
-- Exercises: (1) sand/shallows/sea corridor, wire `height_m`, drowning, leave-
-- and-reenter timer reset, and internals; (2) falling into sea; (3) dry,
-- shallow (< 0.2 m), 0.5 m water, and 0.5 m viscous acid decks; (4) flooding in
-- place at 2.5 m (standing drowns under gravity, safe in zero gravity).
t.world(
    [==[(
    name: "wading",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        'a': (outdoors: true, composition: (substrate: Named("ground"), material: Named("sand_ground"), components: [])),
        's': (outdoors: true, composition: (substrate: Named("ground"), material: Named("sea_shallows"), components: [])),
        'w': (outdoors: true, composition: (substrate: Named("ground"), material: Named("sea_water"), components: [])),
    },
    levels: [
        (
            rows: [
                "aaaasssswwwwww",
                "aaaasssswwwwww",
                "aaaasssswwwwww",
            ],
            structures: [(0, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)

local LAST_X = 13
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
        table.insert(landings, { tick = tick, from = x })
        x = now
    end
end
assert(x == LAST_X, "the crewman walked into the sea, reached " .. x)

-- A step's cooldown is the gap to the next landing, priced by the tile it left.
local seen: { [string]: number } = { dry = 0, wade = 0, swim = 0 }
for i = 1, #landings - 1 do
    local from = landings[i].from
    local gap = landings[i + 1].tick - landings[i].tick
    local zone, add = "dry", 0
    if from >= 8 then
        zone, add = "swim", SWIM_S
    elseif from >= 4 then
        zone, add = "wade", WADE_S
    end
    seen[zone] += 1
    local want = step_ticks(add)
    assert(gap == want, `a step off column {from} ({zone}) takes {want} ticks, took {gap}`)
end
assert(seen.dry >= 3 and seen.wade == 4 and seen.swim >= 4, "every band was walked")
assert(step_ticks(0) < step_ticks(WADE_S) and step_ticks(WADE_S) < step_ticks(SWIM_S), "deeper is slower")

-- Standing in deep water the head stays out: no oxygen loss.
-- Human standing height (2.0 m) crosses the wire via HeightFacet.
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

-- Hold one direction until he stands on column `goal`; every step lands.
local function walk_to(goal: number): ()
    local dir = if goal > t.pos(p) then "east" else "west"
    for _ = 1, 40 * step_ticks(SWIM_S) do
        if t.pos(p) == goal then
            return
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

-- Leaving deep water cancels the running timer immediately: stepping into
-- column 8, waiting 3.5 s, stepping out to shallows (7), stepping right back
-- to 8, lying down and waiting 3.5 s must NOT fire a stale timer.
lie(false)
walk_to(8)
local before_reset = oxy(p)
t.run_seconds(3.5)
walk_to(7)
walk_to(8)
lie(true)
t.run_seconds(3.5)
assert(
    oxy(p) <= before_reset,
    `re-entering deep water resets the 5 s swim timer, oxy {before_reset} -> {oxy(p)}`
)
t.run_seconds(3)
assert(oxy(p) >= before_reset + 5, `fresh 5 s timer fires after re-entry, oxy {before_reset} -> {oxy(p)}`)

-- On internals he lies in the sea and breathes (swimming_tile.dm:164).
local function bottle_row(): number
    for index, id in ipairs(t.stored(p, "back")) do
        if id == "emergency_tank.oxygen" then
            return index
        end
    end
    error("the crewman carries a pocket oxygen tank")
end
lie(false)
t.take_from(p, "back", bottle_row())
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
assert(assert(t.vitals(p)).tank ~= nil, "the valve is open")
walk_to(LAST_X)
lie(true)
local tanked = oxy(p)
t.run_seconds(11)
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

-- A fall into deep water swims too. A deck on level 1 over the sea has a
-- hole east of the spawn; the diver steps in, lands in the sea, stands with
-- his head out, then lies down and drowns as a walker in would.
t.world(
    [==[(
    name: "wading fall",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: {
        'w': (outdoors: true, composition: (substrate: Named("ground"), material: Named("sea_water"), components: [])),
        '.': (outdoors: true, composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (outdoors: true, composition: (substrate: Open)),
    },
    levels: [
        (
            rows: [
                "wwww",
                "wwww",
                "wwww",
            ],
        ),
        (
            rows: [
                "oooo",
                ".ooo",
                "oooo",
            ],
            structures: [(0, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)

local diver = t.join()
t.run_ticks(4)
t.move(diver, "east")
t.run_seconds(3)
local falls = t.ledger_rows("level_changed")
assert(#falls == 1 and falls[1].via == "fall", "the diver fell into the sea, got " .. #falls .. " rows")
local dx, dy = t.pos(diver)
assert(dx == 1 and dy == 1, `the diver lies under the hole, at ({dx}, {dy})`)
t.run_seconds(12)
assert(oxy(diver) == 0, "standing in the sea he keeps his head out, oxy " .. oxy(diver))
t.rest(diver, true)
t.run_ticks(2)
assert(assert(t.body(diver)).posture == "lying", "the diver lies down")
t.run_seconds(11)
assert(oxy(diver) >= 15, "the fall started his swim: lying in it drowns, oxy " .. oxy(diver))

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
            table.insert(ticks, tick)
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
