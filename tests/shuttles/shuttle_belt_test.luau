-- A liner at its berth with a belt in the deck and another ashore, end to end
-- across the hull. Whoever rides the one is set down on the other, but they stay
-- two belts: each keeps its own lever at the berth, in the air and back again.
local bench = require("@helpers/shuttle_bench")

-- Too far aft for the cabin panel to plug in ashore.
local ROW = 29
local SHIP_LEVER = { x = 6, y = ROW + 1 }
local SHORE_LEVER = { x = 1, y = ROW + 1 }

t.set_round_flag("lunatic/tfs:breathing", false)

local function row(x: number, rest: string): string
    return string.format("(%d,%d,%s),", x, ROW, rest)
end
local cables = ""
for x = 0, 2 do
    cables ..= string.format('(x:%d,y:%d,conduit:"power",channel:"l1",kind:"cable",facing:15),', x, ROW)
end
local caller = bench.world("b", 9, 13, {
    shore = ROW,
    cables = cables,
    ground = row(0, '"generator"')
        .. row(2, '"utility_outlet_port"')
        .. row(2, '"conveyor_belt",{"dir":"west"}')
        .. row(1, '"conveyor_belt",{"dir":"west"}')
        .. string.format('(%d,%d,"belt_lever"),', SHORE_LEVER.x, SHORE_LEVER.y),
})

local function aboard(prototype: string, x: number, y: number, properties: { [string]: string }?): ()
    t.staff_edit({
        Spawn = { kind = "structure", prototype = prototype, pos = { x = x, y = y, z = 0 }, properties = properties },
    })
    t.run_ticks(2)
end
-- The window in the ship's side is out, so the belt runs to the very hull.
assert(t.set_composition(3, ROW, "floor", 0, "open"))
for x = 6, 3, -1 do
    aboard("conveyor_belt", x, ROW, { dir = "west" })
end
aboard("belt_lever", SHIP_LEVER.x, SHIP_LEVER.y)
t.run_seconds(5)

local rider = t.join()
local function wait_indoors(): ()
    bench.stand(rider, 6, 18)
end
local function crosses(why: string): ()
    bench.stand(rider, 6, ROW)
    t.run_seconds(2)
    local x, y = t.pos(rider)
    assert(x == 1 and y == ROW, `{why}: set down at {x},{y}`)
end

local function state(lever: { x: number, y: number }): string?
    return assert(t.structure_at(lever.x, lever.y), "the lever stands").state
end
local function shows(ship: string, shore: string, why: string): ()
    assert(state(SHIP_LEVER) == ship, `{why}: the ship's lever shows {state(SHIP_LEVER)}`)
    assert(state(SHORE_LEVER) == shore, `{why}: the shore's lever shows {state(SHORE_LEVER)}`)
end
local function throw(lever: { x: number, y: number }): ()
    local beside = if lever == SHIP_LEVER then lever.x + 1 else lever.x - 1
    bench.stand(rider, beside, lever.y)
    bench.use(rider, lever.x, lever.y, "belt_lever")
    t.run_seconds(0.5)
end

-- Call the ship from the hall and run until it has moved this often.
local function send(moves: number): ()
    wait_indoors()
    bench.use(caller, 8, 20, "berth_console")
    for _ = 1, 20 * t.tick_hz() do
        if #t.ledger_rows("region_moved") >= moves then
            return
        end
        t.run_ticks(1)
    end
    error("the ship never leaves: " .. bench.read(caller))
end

-- ---- at the berth ----------------------------------------------------
crosses("from the ship's belt onto the shore's")
throw(SHIP_LEVER)
throw(SHORE_LEVER)
shows("forward", "forward", "each joined the belt beside it")
throw(SHORE_LEVER)
shows("forward", "stopped", "the shore's lever works the shore's belt alone")

-- ---- the ship away ---------------------------------------------------
send(1)
bench.clean()
t.run_seconds(1)
assert(state(SHORE_LEVER) == "stopped", "the shore's belt keeps its setting")
throw(SHORE_LEVER)
assert(state(SHORE_LEVER) == "forward", "and its lever still works it")
throw(SHORE_LEVER)
wait_indoors()

-- ---- and back --------------------------------------------------------
t.run_seconds(bench.FLIGHT_SECONDS + 3)
assert(#t.ledger_rows("region_moved") == 2, bench.read(caller))
send(3)
t.run_seconds(bench.FLIGHT_SECONDS + 5)
bench.clean()
assert(#t.ledger_rows("region_moved") == 4, bench.read(caller))
shows("forward", "stopped", "docked again, two belts as before")
throw(SHIP_LEVER)
shows("stopped", "stopped", "the ship's lever kept its belt through the flight")
throw(SHORE_LEVER)
shows("stopped", "forward", "and the shore's kept its own")
throw(SHIP_LEVER)
crosses("and the crossing works again")
assert(#t.script_errors() == 0)
