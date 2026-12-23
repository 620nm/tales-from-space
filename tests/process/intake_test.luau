-- The intake (content/lib/process/intake.luau) on a two-level pole: raised it
-- blocks its hatch and nothing below; lowered it can be walked over while the
-- pole and the cage block every level they reach; a body on the hatch keeps
-- the head down until it steps off, and a floored shaft stops it.
local intake = t.content_module("process/intake") :: any

local HATCH = { x = 3, y = 2 }
local SHAFT = 1

t.set_round_flag("lunatic/tfs:breathing", false)

-- `start_level` is where the player stands, one tile west of the column.
local function world(start_level: number, state: string)
    local function structures(level: number): string
        local rows = if level == 2 then `(3, 2, "intake_2", "{state}"), ` else ""
        if level == start_level then
            rows ..= '(2, 2, "player_spawn", { "fallback": true })'
        end
        return rows
    end
    t.world(
        [==[(
    name: "intake shaft",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (substrate: Open)),
    },
    levels: [
        (rows: ["#######", "#.....#", "#.....#", "#.....#", "#######"], structures: []==]
            .. structures(0)
            .. [==[]),
        (rows: ["#######", "#.....#", "#..o..#", "#.....#", "#######"], structures: []==]
            .. structures(1)
            .. [==[]),
        (rows: ["#######", "#.....#", "#.....#", "#.....#", "#######"], structures: []==]
            .. structures(2)
            .. [==[]),
    ],
)]==],
        0
    )
    local player = t.join()
    t.run_ticks(4)
    return player
end

local function assert_at(player: number, x: number, why: string)
    local px, py = t.pos(player)
    assert(px == x and py == HATCH.y, `{why}: expected x {x}, got ({px}, {py})`)
end

local function step(player: number, direction: "east" | "west")
    t.move(player, direction)
    t.run_seconds(1)
end

local function click(player: number)
    local target = assert(t.target_at(player, HATCH.x, HATCH.y, "intake_2"), "the intake is in view")
    t.click(player, HATCH.x, HATCH.y, target)
    t.run_ticks(2)
end

-- The intake's latest state, whichever level the player stands on.
local function state(player: number): string
    local rows = t.ledger_rows("structure_state_set")
    assert(#rows > 0, "the intake has moved")
    return tostring(rows[#rows].state)
end

local function clips(count: number)
    t.run_seconds(count * intake.CLIP_SECONDS + 0.3)
end

-- 1. On the hatch's level.
local p = world(2, "raised")
step(p, "east")
assert_at(p, 2, "the raised head blocks the hatch")
click(p)
assert(state(p) == "lowering_1", "a bare hand sends it down, got " .. state(p))
step(p, "east")
assert_at(p, 2, "the open shaft blocks the hatch")
clips(2)
assert(state(p) == "lowered_2", "the head hangs two levels down, got " .. state(p))
step(p, "east")
assert_at(p, 3, "the shut hatch can be walked on")

-- 2. A body on the hatch keeps the head under it.
click(p)
clips(3)
assert(state(p) == "lowered_1", "the head waits under the hatch, got " .. state(p))
step(p, "west")
clips(2)
assert(state(p) == "raised", "and comes up once the hatch is clear, got " .. state(p))

-- 3. A floor laid across the shaft stops the pole above it.
assert(t.set_composition(HATCH.x, HATCH.y, "floor", SHAFT), "the shaft is floored over")
click(p)
clips(3)
assert(state(p) == "lowered_1", "the pole stops at the floor, got " .. state(p))

-- 4. The bottom level: clear while the head is up, blocked by the cage.
p = world(0, "raised")
step(p, "east")
assert_at(p, 3, "nothing hangs here while the head is up")
p = world(0, "lowered_2")
step(p, "east")
assert_at(p, 2, "the cage blocks its tile")

-- 5. The level between: the pole blocks its tile.
p = world(1, "lowered_2")
step(p, "east")
assert_at(p, 2, "the pole blocks its tile")
click(p)
assert(state(p) == "raising_2", "it answers from any level it reaches, got " .. state(p))
clips(2)
assert(state(p) == "raised", "the head is back up, got " .. state(p))

assert(#t.script_errors() == 0, "no handler failed")
