-- One belt cut in two and mended: a part with its own outlet runs on with no
-- control at all, two runs obey a lever each, and once joined they are one belt
-- that both levers work. A lever whose belt is gone shows it.
local bench = require("@helpers/belt_bench")

local END_X, END_Y = bench.END_X, bench.END_Y
local NEAR_LEVER = { x = 3, y = 4 }
local FAR_LEVER = { x = 8, y = 4 }
-- It works one length lying by itself at (12, 1).
local LONE_LEVER = { x = 11, y = 1 }

-- A second outlet, by the near end, on a branch of the same cable.
local cables = {}
for x = 2, 11 do
    cables[#cables + 1] =
        `                (x: {x}, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),\n`
end
local p = bench.world({
    structures = [==[
                (2, 4, "utility_outlet_port"),
                (3, 4, "belt_lever"),
                (8, 4, "belt_lever"),
                (12, 1, "conveyor_belt"),
                (11, 1, "belt_lever"),
]==],
    links = "(2, 2, 3, 4), (12, 1, 11, 1)",
    conduits = table.concat(cables),
})
t.run_seconds(1)

local function state(lever: { x: number, y: number }): string?
    return assert(t.structure_at(lever.x, lever.y), "the lever stands").state
end

local function throw(lever: { x: number, y: number }): ()
    bench.put(p, lever.x, lever.y - 1)
    bench.click(p, lever.x, lever.y, "belt_lever")
end

local function rides(x: number, to_x: number, to_y: number, why: string): ()
    local at_x, at_y = bench.ride(p, x, 2)
    assert(at_x == to_x and at_y == to_y, `{why}: left at {at_x},{at_y}`)
end

-- ---------------------------------------------------------------
-- 1. Cut between the outlets. The near part keeps the lever; the far part
--    has no control, and runs whatever that lever says.
-- ---------------------------------------------------------------
bench.put(p, 5, 3)
t.give(p, "crowbar")
bench.click(p, 5, 2, "conveyor_belt")
t.run_seconds(4.5)
assert(t.structure_at(5, 2) == nil, "the middle length comes up")
t.drop(p)
t.run_ticks(2)
rides(2, 5, 2, "the near part runs to the cut")
throw(NEAR_LEVER)
assert(state(NEAR_LEVER) == "stopped", "the lever stopped its own part")
rides(3, 3, 2, "the near part")
rides(6, END_X, END_Y, "the far part, with nothing to switch it, runs on")

-- ---------------------------------------------------------------
-- 2. The far part takes a lever of its own, and the two disagree.
-- ---------------------------------------------------------------
throw(FAR_LEVER)
t.run_seconds(1)
assert(state(FAR_LEVER) == "forward", `the far lever joined the nearer run: {state(FAR_LEVER)}`)
assert(state(NEAR_LEVER) == "stopped", "and left the other alone")

-- ---------------------------------------------------------------
-- 3. The length laid back makes one belt. The older part's setting stands,
--    both levers show it, and either works the whole.
-- ---------------------------------------------------------------
bench.put(p, 5, 3)
bench.click(p, 5, 2, "belt_stack")
bench.click(p, 4, 2, "conveyor_belt")
t.run_seconds(1)
assert(state(NEAR_LEVER) == "stopped" and state(FAR_LEVER) == "stopped", `one belt, one position: {state(FAR_LEVER)}`)
rides(6, 6, 2, "the far tiles stop with it")
throw(FAR_LEVER)
assert(state(NEAR_LEVER) == "forward" and state(FAR_LEVER) == "forward", "the far lever starts all of it")
rides(2, END_X, END_Y, "from end to end")
throw(NEAR_LEVER)
assert(state(NEAR_LEVER) == "stopped" and state(FAR_LEVER) == "stopped", "and the near one stops it")

-- ---------------------------------------------------------------
-- 4. With its last length pried up, a lever has no belt and says so unasked.
-- ---------------------------------------------------------------
assert(state(LONE_LEVER) == "forward", "the lone length runs")
bench.put(p, 12, 2)
t.give(p, "crowbar")
bench.click(p, 12, 1, "conveyor_belt")
t.run_seconds(4.5)
assert(t.structure_at(12, 1) == nil, "the lone length comes up")
assert(state(LONE_LEVER) == "stopped", `a lever without a belt: {state(LONE_LEVER)}`)
assert(#t.script_errors() == 0, "cutting and mending raises no script errors")
