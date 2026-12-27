-- The belt's button and levers: whichever is used, the belt obeys, all of
-- them show it, and the setting outlasts a power cut.
local bench = require("@helpers/belt_bench")

local END_X, END_Y = bench.END_X, bench.END_Y
local BUTTON = { x = 4, y = 1 }
local LEVER = { x = 3, y = 4 }
-- Nobody has joined this one to anything.
local LOOSE_LEVER = { x = 5, y = 4 }

local function state(spot: { x: number, y: number }): string?
    return assert(t.structure_at(spot.x, spot.y), "the control stands").state
end

local function all_show(position: string, why: string): ()
    for _, spot in { BUTTON, LEVER, LOOSE_LEVER } do
        assert(state(spot) == position, `{why}: the control at {spot.x},{spot.y} shows {state(spot)}`)
    end
end

local p = bench.world({
    structures = [==[
                (4, 1, "belt_button", { "mount": "north" }),
                (3, 4, "belt_lever"),
                (5, 4, "belt_lever"),
]==],
    links = "(2, 2, 4, 1), (2, 2, 3, 4)",
})
t.run_seconds(1)

local function press_button(): ()
    bench.put(p, 3, 1)
    bench.click(p, BUTTON.x, BUTTON.y, "belt_button")
end

local function throw(spot: { x: number, y: number }, gesture: string?): ()
    bench.put(p, spot.x, spot.y - 1)
    bench.click(p, spot.x, spot.y, "belt_lever", gesture)
end

local function rides(x: number, to_x: number, to_y: number, why: string): ()
    local at_x, at_y = bench.ride(p, x, 2)
    assert(at_x == to_x and at_y == to_y, `{why}: left at {at_x},{at_y}`)
end

-- ---------------------------------------------------------------
-- 1. A mapped control shows its belt running; the first throw of a lever
--    with no belt joins the nearest and changes nothing else.
-- ---------------------------------------------------------------
assert(state(BUTTON) == "forward" and state(LEVER) == "forward", "linked controls show the belt")
assert(state(LOOSE_LEVER) == "stopped", "a lever with no belt shows none running")
throw(LOOSE_LEVER)
t.run_seconds(1)
all_show("forward", "joined by hand")
rides(3, END_X, END_Y, "joining does not stop the belt")

-- ---------------------------------------------------------------
-- 2. The button stops it, and it stays stopped through a power cut.
-- ---------------------------------------------------------------
press_button()
all_show("stopped", "the button")
rides(3, 3, 2, "a stopped belt")
bench.cut_power()
bench.restore_power()
t.run_seconds(1)
all_show("stopped", "after a power cut")
rides(3, 3, 2, "power does not undo the button")

-- ---------------------------------------------------------------
-- 3. Either lever works it, both ways, and a push on a running belt stops it.
-- ---------------------------------------------------------------
throw(LEVER, "secondary")
all_show("reverse", "one lever pushed back")
rides(6, 1, 2, "backwards, it carries out of its near end")
throw(LOOSE_LEVER)
all_show("stopped", "the other lever")
throw(LOOSE_LEVER)
all_show("forward", "and forward")

-- ---------------------------------------------------------------
-- 4. A screwdriver makes a lever one-way; a multitool steps the pace.
-- ---------------------------------------------------------------
t.give(p, "screwdriver")
throw(LEVER)
t.drop(p)
t.run_ticks(2)
throw(LEVER)
all_show("stopped", "the one-way lever still stops")
throw(LEVER, "secondary")
all_show("forward", "but never reverses")

t.give(p, "multitool")
throw(LEVER, "secondary")
t.drop(p)
t.run_ticks(2)
bench.put(p, 3, 2)
t.run_seconds(0.35)
bench.at(p, 3, 2, "at half a second a tile the belt is slower than it was made")
t.run_seconds(0.35)
bench.at(p, 4, 2, "and moves on at its own pace")
assert(#t.script_errors() == 0, "the controls run without script errors")

-- ---------------------------------------------------------------
-- 5. A program on the network's access point switches the belt joined to it.
-- ---------------------------------------------------------------
local PROGRAM = [==[
local c = {}
if event.kind == 'button' then
  for _, d in ipairs(devices) do
    if d.kind == 'belt' then
      table.insert(c, { mac = d.mac, op = 'belt', id = 'line', running = not d.belt.running })
    end
  end
  return { commands = c, accepted = true, status = 'idle' }
end
return { commands = c }
]==]
p = bench.world({
    files = '"line": (name: "line", ext: "disl", body: r#"' .. PROGRAM .. '"#)',
    structures = [==[
                (11, 1, "access_point", { "device_link_1": "network_card", "file.line": true, "program.controller": "line", "mount": "north" }),
                (8, 1, "airlock_button", { "mount": "north" }),
]==],
    links = "(11, 1, 8, 1), (11, 1, 2, 2)",
})
t.run_seconds(3)
bench.put(p, 7, 1)
bench.click(p, 8, 1, "airlock_button")
t.run_seconds(1)
rides(3, 3, 2, "the program stopped the belt")
assert(#t.ledger_rows("disl_fault") == 0 and #t.script_errors() == 0, "and nothing faulted")
