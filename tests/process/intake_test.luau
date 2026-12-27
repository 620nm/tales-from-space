-- One frame fits a single deck. The hand winch extends the same machine into
-- a shaft, blocking only the hatch, pole and head cells it currently occupies.
local bench = require("@helpers/liquid_bench")
local controls = require("@helpers/ui_controls")

local X, Y = 3, 2
local HATCH_Z = 5
local CLIP_SECONDS = 1.2

local function click(player: number, x: number, y: number, id: string): ()
    local target = assert(t.target_at(player, x, y, id), "in reach: " .. id)
    t.click(player, x, y, target)
    t.run_ticks(2)
end

local function panel(player: number): controls.Record
    local data = controls.record(controls.state(player, "intake").data)
    assert(data.kind == "intake" and data.powered == false, "the winch works without electricity")
    return data
end

local function blocked(player: number, reason: string): ()
    local data = panel(player)
    assert(data.can_lower == false and data.reason == reason, `expected {reason}, got {tostring(data.reason)}`)
    local scope = assert(t.ui_document(player, "intake"))
    assert(controls.node(player, "/act/lower", scope).disabled == true, "no downward step through " .. reason)
end

local function assemble(): ()
    local p = bench.world({
        environment = bench.ONE_G,
        rows = { "######", "#____#", "#____#", "#____#", "######" },
        structures = [==[(2, 2, "player_spawn"), (3, 2, "machine_frame")]==],
        items = [==[
            (1, 1, "cable_coil", { "units": 5 }),
            (1, 2, "machine_board.intake"),
            (1, 3, "cable_coil", { "units": 1 }),
            (2, 1, "glass", { "units": 1 }),
            (2, 3, "screwdriver"),
            (3, 3, "crowbar"),
        ]==],
        pools = {},
    })
    t.run_seconds(1)
    local function take(x: number, y: number, id: string): ()
        assert(t.hands(p).held == nil, "empty hand for " .. id)
        click(p, x, y, id)
        assert(t.hands(p).held == id, "picked up " .. id)
    end
    local function site(id: string, state: string): ()
        local unit = assert(t.structure_at(X, Y))
        assert(unit.id == id and unit.state == state, `expected {id} {state}, got {unit.id} {tostring(unit.state)}`)
    end

    take(1, 1, "cable_coil")
    click(p, X, Y, "machine_frame")
    t.run_seconds(2.5)
    site("machine_frame", "wired")
    take(1, 2, "machine_board.intake")
    click(p, X, Y, "machine_frame")
    site("machine_frame", "boarded")
    take(1, 3, "cable_coil")
    click(p, X, Y, "machine_frame")
    take(2, 1, "glass")
    click(p, X, Y, "machine_frame")
    take(2, 3, "screwdriver")
    click(p, X, Y, "machine_frame")
    t.run_seconds(4.5)
    site("intake", "raised")
    t.run_seconds(2.5) -- First grid reading after assembly.

    t.swap_hands(p)
    t.tick()
    click(p, X, Y, "intake")
    blocked(p, "limit")
    t.ui_close(p, "intake")
    t.swap_hands(p)
    t.tick()
    click(p, X, Y, "intake")
    site("intake", "open")
    t.swap_hands(p)
    t.tick()
    take(3, 3, "crowbar")
    click(p, X, Y, "intake")
    t.run_seconds(4.5)
    site("machine_frame", "empty")
    assert(t.item_at(X, Y, "machine_board.intake"), "recover the intake board")
    assert(t.stack_count(assert(t.target_at(p, X, Y, "cable_coil"))) == 6, "recover frame and board wiring")
    assert(t.stack_count(assert(t.target_at(p, X, Y, "glass"))) == 1, "recover the glass")
    assert(#t.script_errors() == 0, "assembly and dismantling succeeded")
end

local SHAFT = [==[(
    name: "intake shaft",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (substrate: Open)),
    },
    levels: [
        (rows: ["######", "#....#", "#....#", "######"]),
        (rows: ["######", "#....#", "#....#", "######"],
            structures: [(2, 2, "player_spawn", { "jobs": "medic" }), %s], items: [%s]),
        (rows: ["######", "#....#", "#..o.#", "######"],
            structures: [(2, 2, "player_spawn", { "jobs": "engineer" })]),
        (rows: ["######", "#....#", "#..o.#", "######"]),
        (rows: ["######", "#....#", "#..o.#", "######"]),
        (rows: ["######", "#....#", "#....#", "######"],
            structures: [(2, 2, "player_spawn", { "jobs": "assistant" }), (3, 2, "intake")]),
    ],
)]==]

local function shaft(obstacle: string, item: string?): number
    t.world(SHAFT:format(obstacle, item or ""), 0)
    t.set_round_flag("lunatic/tfs:breathing", false)
    local p = t.join("assistant")
    t.run_seconds(1)
    click(p, X, Y, "intake")
    return p
end

local function step(player: number, direction: "east" | "west", expected: number, why: string): ()
    t.move(player, direction)
    t.run_seconds(1)
    local x, y = t.pos(player)
    assert(x == expected and y == Y, `{why}: expected x {expected}, got ({x}, {y})`)
end

local function state(expected: string): ()
    local rows = t.ledger_rows("structure_state_set")
    assert(#rows > 0, "expected intake motion: " .. expected)
    local actual = tostring(rows[#rows].state)
    assert(actual == expected, `expected {expected}, got {actual}`)
end

local function press(player: number, action: string): ()
    controls.script_action(player, action, "intake")
    t.run_ticks(2)
end

local function settled(player: number, depth: number): ()
    local data = panel(player)
    assert(data.travel == "idle" and data.automatic == false, "the winch has stopped")
    assert(data.depth == depth and data.level == HATCH_Z - depth, `the head rests {depth} decks down`)
    assert(data.depth_m == depth * assert(t.tile()).height_m, "the gauge reads the hanging length in meters")
    state(if depth == 0 then "raised" else "lowered_" .. depth)
end

assemble()

local operator = shaft('(3, 2, "machine_frame")')
press(operator, "lower")
t.run_seconds(CLIP_SECONDS + 0.5)
press(operator, "bottom")
t.run_seconds(3 * CLIP_SECONDS + 0.5)
settled(operator, 3)
blocked(operator, "occupied")
assert(#t.script_errors() == 0, "a fixture stops descent cleanly")

operator = shaft('(3, 2, "floor_drain")')
press(operator, "bottom")
t.run_seconds(5 * CLIP_SECONDS)
settled(operator, 3)
blocked(operator, "occupied")
assert(#t.script_errors() == 0, "a recessed fitting reserves the pole seat")

operator = shaft("", '(3, 2, "wrench")')
press(operator, "bottom")
t.run_seconds(5 * CLIP_SECONDS)
settled(operator, 3)
blocked(operator, "occupied")
assert(#t.script_errors() == 0, "a loose tool stops the cage")

operator = shaft("")
local bottom = t.join("medic")
local beside_pole = t.join("engineer")
t.run_seconds(1)
step(operator, "east", 2, "the raised head blocks the hatch")
step(bottom, "east", 3, "the undeployed head occupies no space below")
press(operator, "lower")
state("lowering_1")
step(operator, "east", 2, "the opening hatch blocks passage")
t.run_seconds(CLIP_SECONDS)
settled(operator, 1)
step(operator, "east", 3, "the closed hatch can be walked over")
assert(panel(operator).can_raise == false, "a body on the hatch prevents the head coming up")
assert(controls.node(operator, "/act/raise").disabled == true, "the winch cannot raise into the operator")
step(operator, "west", 2, "the operator steps clear")

press(operator, "bottom")
state("lowering_2")
t.run_seconds(0.5)
assert(panel(operator).automatic == true, "the winch is running continuously")
press(operator, "stop")
t.run_seconds(2 * CLIP_SECONDS)
settled(operator, 2)
press(operator, "bottom")
t.run_seconds(2 * CLIP_SECONDS + 0.5)
settled(operator, 3)
blocked(operator, "occupied")
step(bottom, "west", 2, "the lower deck clears")
press(operator, "lower")
state("lowering_4")
t.run_seconds(CLIP_SECONDS + 0.5)
settled(operator, 4)
blocked(operator, "floor")
step(bottom, "east", 2, "the hanging head blocks the bottom deck")
step(beside_pole, "east", 2, "the pole blocks the shaft above the head")

press(operator, "raise")
state("raising_4")
t.run_seconds(CLIP_SECONDS + 0.5)
settled(operator, 3)
step(bottom, "east", 3, "the head has vacated the bottom deck")
press(operator, "stow")
state("raising_3")
t.run_seconds(3 * CLIP_SECONDS + 0.5)
settled(operator, 0)
step(operator, "east", 2, "the raised head blocks the hatch again")
step(bottom, "west", 2, "the bottom deck clears for the fall")
local before = #t.ledger_rows("level_changed")
step(beside_pole, "east", 3, "the retracted pole leaves the shaft open")
local falls = t.ledger_rows("level_changed")
assert(#falls == before + 1 and falls[#falls].via == "fall", "the player falls through the vacated pole cell")

assert(t.set_composition(X, Y, "floor", HATCH_Z - 1), "floor over the first opening")
t.run_seconds(1)
blocked(operator, "no_void")
assert(#t.script_errors() == 0, "no winch handler failed")

-- Fill the engine's entire 16-level frame. The last cell is open too,
-- so only the edge of the map can stop the stroke.
local SHAFT_DEPTH = 15
local abyss = [==[(
    name: "deep shaft",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (substrate: Open)),
    },
    levels: [
        %s
        (rows: ["######", "#....#", "#....#", "######"],
            structures: [(2, 2, "player_spawn", {"fallback": true}), (3, 2, "intake")]),
    ],
)]==]
t.world(abyss:format(string.rep('(rows: ["######", "#....#", "#..o.#", "######"]),', SHAFT_DEPTH)), 0)
t.set_round_flag("lunatic/tfs:breathing", false)
local deep = t.join()
t.run_seconds(1)
click(deep, X, Y, "intake")
press(deep, "bottom")
t.run_seconds(SHAFT_DEPTH * CLIP_SECONDS + 1)
local through = panel(deep)
assert(through.depth == SHAFT_DEPTH and through.level == 0 and through.automatic == false, "all the way down")
blocked(deep, "limit")
press(deep, "stow")
t.run_seconds(SHAFT_DEPTH * CLIP_SECONDS + 1)
assert(panel(deep).depth == 0 and panel(deep).travel == "idle", "the entire bar retracts")
assert(#t.script_errors() == 0, "full-depth travel finishes cleanly")
