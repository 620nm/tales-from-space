-- Fall into level -1, swim to its solid wall, and climb back onto level 0.
-- At the depth boundaries, nonvolatile lube holds a precise liquid volume.
type Shore = "open" | "ceiling" | "blocked" | "catwalk"

local START = "You start climbing."
local BUSY = "You can't start another climb yet."
local LANDED = "You climb up onto the ledge."
local CEILING = "There is a ceiling above you."
local HIGH = "The ledge is too high up."
local BLOCKED = "There is something blocking the ledge."

local function at(player: number, x: number, why: string): ()
    local px, py = t.pos(player)
    assert(px == x and py == 1, `{why}, got ({px}, {py})`)
end

local function level_change(
    row: SpecLedgerRow,
    from_z: number,
    to_x: number,
    to_z: number,
    via: "fall" | "script"
): ()
    local from = assert(row.pos, "the level change records its origin")
    local destination = row.to
    assert(type(destination) == "table", "the level change records its destination")
    local to = destination :: { number }
    assert(
        from[3] == from_z and to[1] == to_x and to[2] == 1 and to[3] == to_z,
        "the level change joins the expected tiles"
    )
    assert(row.via == via and row.levels == 1, "the body changed one level via " .. via)
end

local function swim_to_wall(shore: Shore, depth_m: number?): number
    local pit = if depth_m == nil then "~~" else "ll"
    local deck = if shore == "catwalk" then "c" else "."
    local ceiling = if shore == "ceiling" then "p" else "."
    local crate = if shore == "blocked" then ', (4, 1, "crate")' else ""
    local paint = if depth_m == nil then "" else '(2, 1, "pool"), (3, 1, "pool")'
    local moles = (depth_m or 2) * 970000 / 120 -- 1 m² tiles and lube's density and molar mass
    local source = [==[(
        name: "ledge climb",
        needs: ["gravity"],
        environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
        levels_below_ground: 1,
        legend: {
            '.': (outdoors: true, composition: ()),
            'c': (outdoors: true, composition: (components: [(component: "catwalk")])),
            'p': (outdoors: true, composition: (components: [(component: "station_base")])),
        },
        ground: (
            legend: { '~': (liquid: Some("sea_water")), 'l': (height: -1) },
            rows: ["......", "..%s..", "......"],
        ),
        levels: [
            (rows: ["......", "...%s..", "......"], painted: [%s]),
            (rows: ["......", "...%s..", "......"], structures: [(1, 1, "player_spawn")%s]),
        ],
        blends: {
            "pool": (rows: [("lube:liquid", %.12f), ("o2", 5.24), ("n2", 19.71)], temperature_k: 293.15, amount: total),
        },
    )]==]
    t.world(source:format(pit, deck, paint, ceiling, crate, moles), 0, "free_build")
    t.set_round_flag("lunatic/tfs:breathing", false)

    local player = t.join()
    t.run_ticks(4)
    at(player, 1, "the swimmer starts on the dry shore")
    t.move(player, "east")
    t.run_seconds(3)
    local falls = t.ledger_rows("level_changed")
    assert(#falls == 1, "entering the open basin drops the swimmer once")
    level_change(falls[1], 0, 2, -1, "fall")

    t.move(player, "east")
    t.run_seconds(1.5)
    at(player, 3, "the swimmer reaches the lower wall")
    local liquid = assert(t.room_liquid(3, 1, -1), "there is a lower cell beside the wall")
    if depth_m ~= nil then
        assert(math.abs((liquid.lube or 0) - depth_m * 1000) < 1e-6, "the lower pool holds the requested depth")
    else
        assert((liquid.water or 0) > 2900, "the basin still contains a full-depth sea")
    end
    t.messages(player)
    return player
end

local function hear(player: number, wanted: string): ()
    local lines = t.messages(player)
    assert(table.find(lines, wanted) ~= nil, `missing "{wanted}" from {table.concat(lines, " | ")}`)
end

local function begin(player: number): SpecLedgerRow
    local starts_before = #t.ledger_rows("do_after_started")
    t.move(player, "east")
    t.run_ticks(2)
    at(player, 3, "bumping the full wall cannot walk up it")
    hear(player, START)
    local starts = t.ledger_rows("do_after_started")
    assert(#starts == starts_before + 1, "the bump starts a single climb wait")
    return starts[#starts]
end

local function finish(player: number, started: SpecLedgerRow): ()
    local wait_ticks = 2 * t.tick_hz()
    t.run_ticks(started.tick + wait_ticks - t.now() - 1)
    at(player, 3, "the swimmer is still below one tick before two seconds")
    assert(#t.ledger_rows("level_changed") == 1, "the climb has not placed the swimmer early")
    t.run_ticks(2)
    at(player, 4, "the swimmer lands on the shore after two seconds")
    hear(player, LANDED)
    local changes = t.ledger_rows("level_changed")
    assert(#changes == 2, "the climb records exactly one new level change")
    level_change(changes[2], -1, 4, 0, "script")
    assert(changes[2].tick - started.tick == wait_ticks, "placement occurs at the two-second deadline")
    assert(#t.script_errors() == 0, "the successful climb raises no script errors")
end

local function repeat_bump(player: number, expect_notice: boolean): ()
    local attempts = #t.ledger_rows("do_after_started")
    t.move(player, "east")
    t.run_ticks(2)
    at(player, 3, "the repeated bump leaves the swimmer below")
    assert(#t.ledger_rows("do_after_started") == attempts, "another bump starts no new wait")
    local messages = t.messages(player)
    assert(table.find(messages, START) == nil, "the repeated bump announces no new climb")
    local notice = table.find(messages, BUSY)
    assert((notice ~= nil) == expect_notice, "only the first bump after the wait reports the busy climb")
    if notice ~= nil then
        assert(table.find(messages, BUSY, notice + 1) == nil, "one notice per attempt")
    end
end

local swimmer = swim_to_wall("open", nil)
local interrupted_wait = begin(swimmer)
t.move(swimmer, "west")
t.run_seconds(1.25)
at(swimmer, 2, "swimming away interrupts the climb")
local interrupts = t.ledger_rows("do_after_interrupted")
assert(#interrupts == 1 and interrupts[1].started == interrupted_wait.seq, "the started climb's guard was interrupted")
assert(#t.ledger_rows("level_changed") == 1, "the canceled climb never placed the swimmer")
assert(table.find(t.messages(swimmer), LANDED) == nil, "the canceled climb does not report success")
t.move(swimmer, "east")
t.run_seconds(1.25)
local canceled = begin(swimmer)
assert(canceled.tick < interrupted_wait.tick + 3 * t.tick_hz(), "movement released the attempt before expiry")

-- A transfer cancels the parked task without resuming the closure.
assert(t.cancel_tasks(t.body_id(swimmer)) == 1, "the parked climb is canceled")
t.run_seconds(1.5)
repeat_bump(swimmer, false)
t.run_ticks(canceled.tick + 2 * t.tick_hz() + 1 - t.now())
repeat_bump(swimmer, true)
t.run_ticks(canceled.tick + 3 * t.tick_hz() - 2 - t.now())
repeat_bump(swimmer, false)
t.run_ticks(canceled.tick + 3 * t.tick_hz() + 1 - t.now())
local retry = begin(swimmer)
repeat_bump(swimmer, false)
finish(swimmer, retry)

-- A level is 3 m tall. Two meters of liquid leaves precisely a 1 m rise.
local edge = swim_to_wall("open", 2)
finish(edge, begin(edge))

local function refuses(shore: Shore, depth_m: number?, wanted: string?): ()
    local player = swim_to_wall(shore, depth_m)
    t.move(player, "east")
    t.run_ticks(2)
    local lines = t.messages(player)
    for _, hint in { CEILING, HIGH, BLOCKED } do
        assert(
            (table.find(lines, hint) ~= nil) == (wanted == hint),
            `unexpected refusal at the {shore} shore ({depth_m or "sea"}). Heard {table.concat(lines, " | ")}`
        )
    end
    assert(
        table.find(lines, START) == nil and #t.ledger_rows("do_after_started") == 0,
        "a refusal starts no climb"
    )
    t.run_seconds(2.25)
    at(player, 3, "the refused swimmer stays below")
    assert(#t.ledger_rows("level_changed") == 1, "the refusal makes no climb placement")
    assert(#t.script_errors() == 0, "the refusal raises no script errors")
end

refuses("ceiling", nil, CEILING)
refuses("blocked", nil, BLOCKED)
refuses("catwalk", 2, nil)
-- This 1.00000002 m rise rounds down to the one-meter limit in f32.
refuses("open", 1.99999998, HIGH)
refuses("open", 1.99, HIGH)
refuses("open", 1.2, HIGH)
refuses("open", 1.19, nil)
