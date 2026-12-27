-- Build the second winch from cabin stock and deliver slurry to the common
-- furnace inlet while the original rig stays stowed.
local rig = require("@helpers/tholin_rig")
local controls = require("@helpers/ui_controls")

t.world_file("tholin_rig.ron", 0, "free_build")
local builder = t.join()
t.run_seconds(3)
local _, spawn_y = t.pos(builder)
if spawn_y == 5 then
    t.move(builder, "north")
    t.run_seconds(1)
    t.move(builder, "north")
    t.run_seconds(1)
end
t.move(builder, "west")
t.run_seconds(1)
local x, y = t.pos(builder)
assert(x == 5 and y == 3, "the pad is accessible from either crew station")

local function click(at_x: number, at_y: number, id: string): ()
    local target = assert(t.target_at(builder, at_x, at_y, id), "visible on deck: " .. id)
    t.click(builder, at_x, at_y, target)
    t.run_ticks(2)
end

local function fit(at_x: number, at_y: number, id: string): ()
    assert(t.hands(builder).held == nil, "empty hand for " .. id)
    click(at_x, at_y, id)
    assert(t.hands(builder).held == id, "picked up " .. id)
    click(5, 2, "machine_frame")
end

fit(4, 2, "machine_board.intake")
fit(4, 3, "cable_coil")
fit(4, 4, "glass")
fit(6, 2, "screwdriver")
t.run_seconds(7) -- Close the frame and allow a grid reading.
t.swap_hands(builder)
t.tick()
click(5, 2, "intake")
t.run_seconds(0.6)

local function panel(): controls.Record
    return controls.record(controls.state(builder, "intake").data)
end

local hatch = panel()
assert(hatch.depth == 0 and hatch.powered == true and hatch.on == false, "new winch has power")
controls.script_action(builder, "bottom", "intake")
t.run_seconds(5)
local head = panel()
assert(head.depth == 3 and head.level == -3 and head.travel == "idle", "head settles in the sea")
assert(head.service == 1 and head.rate_lps == 10, "one tile at the stock draw rate")
assert(head.camera == nil and #controls.text(head.sonar) == 121, "the new winch sounds the basin")
rig.draw(builder, nil)
controls.script_action(builder, "stow", "intake")
t.run_seconds(5)
local stowed = panel()
assert(stowed.depth == 0 and stowed.level == 0 and stowed.travel == "idle")
assert(#t.script_errors() == 0)
