local ui_controls = require("@helpers/ui_controls")

-- Two ships are steered over the shuttle yard and land. Somebody in a closed room
-- under them and somebody in a closed cabin aboard are told nothing of either: no
-- grid, no pose, no slide of the sky, no sound that says where a ship is.
t.world_file("shuttle_yard.ron", 0, "free_build")
local caller = t.join()
local pilots = { a = t.join(), b = t.join() }
local inner, cabin, window = t.join(), t.join(), t.join()
t.run_seconds(1)

local function rows(event: string): { any }
    return t.ledger_rows(event) :: any
end

local function stand(player: number, x: number, y: number, z: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = z } } })
    t.run_ticks(2)
end

-- Walls round one tile of the ground hall, on the way the courier takes, and one
-- across the passage from the liner's cabin to its hatch.
for x = 8, 10 do
    for y = 25, 27 do
        if x ~= 9 or y ~= 26 then
            assert(t.set_composition(x, y, "wall", 0))
        end
    end
end
assert(t.set_composition(30, 41, "wall", 0))
stand(inner, 9, 26, 0)
stand(cabin, 30, 42, 0)
stand(window, 33, 38, 0)
stand(pilots.a, 10, 13, 2)
stand(pilots.b, 30, 39, 0)
stand(caller, 29, 45, 0)
t.click(caller, 29, 44, (assert(t.target_at(caller, 29, 44, "berth_console"))))

-- What a player was told of a ship or of its motion since the last look.
local OUTSIDE: { [string]: boolean } = {
    GridFrameDocument = true,
    GridPoseDocument = true,
    GridFootprintDocument = true,
    OpenSkyDocument = true,
    OpenGroundDocument = true,
    MapSurroundingsDocument = true,
}
type Told = { outside: number, sky: number, sounds: { string } }
local told: { [number]: Told } = {}
for _, player in { inner, cabin, window } do
    t.received(player)
    told[player] = { outside = 0, sky = 0, sounds = {} }
end
local function run(seconds: number): ()
    for _ = 1, seconds * 2 do
        t.run_seconds(0.5)
        for player, so_far in told do
            for _, frame in t.received(player) :: any do
                if OUTSIDE[frame.kind] or (frame.document ~= nil and frame.document ~= 0 and frame.kind ~= "UiSceneDocument") then
                    so_far.outside += 1
                end
                if frame.kind == "MapSurroundingsDocument" then
                    so_far.sky += 1
                elseif frame.kind == "SoundEvent" then
                    local at = frame.value.at
                    so_far.sounds[#so_far.sounds + 1] = `{at.x},{at.y},{at.z}`
                end
            end
        end
    end
end

local function helm(pilot: number): ()
    local x, y = t.pos(pilot)
    t.messages(pilot)
    t.click(pilot, x - 1, y - 1, (assert(t.target_at(pilot, x - 1, y - 1, "flight_panel"))))
    t.run_ticks(2)
    local said = table.concat(t.messages(pilot), " ")
    assert(string.find(said, "You have the helm", 1, true), said)
end

-- Of the two ships that are steered here. The tanker keeps its timetable meanwhile.
local function steered(): number
    local count = 0
    for _, row in rows("region_moved") do
        count += if row.placement == "tanker" then 0 else 1
    end
    return count
end

-- The liner leaves pad B, the courier the upper terminal. Then the courier flies
-- south over the hall and the closed room, and both change sides.
run(6)
helm(pilots.b)
run(4)
assert(steered() == 2, "both ships are up")
helm(pilots.a)
ui_controls.press(pilots.a, "/act/climb")
run(7)
t.hold_direction(pilots.a, "south")
run(3)
t.hold_direction(pilots.a, "east")
t.hold_direction(pilots.b, "east")
run(5)
t.hold_direction(pilots.a)
t.hold_direction(pilots.b)
run(2)
ui_controls.press(pilots.a, "/act/release")
ui_controls.press(pilots.b, "/act/release")
run(32)
assert(steered() == 4, `both ships are down, after {steered()} moves`)

assert(told[window].outside > 100 and told[window].sky > 4, `the window tells {told[window].outside} things, the sky {told[window].sky}`)
local closed: { [string]: number } = { ["the inner room"] = inner, ["the closed cabin"] = cabin }
for who, player in closed do
    assert(told[player].outside == 0, `{who} is told {told[player].outside} things of a ship`)
end
-- The room hears the consoles on the ground, and the cabin its own panel.
local consoles: { [string]: boolean } = { ["29,44,0"] = true, ["11,29,0"] = true, ["10,30,0"] = true }
for _, at in told[inner].sounds do
    assert(consoles[at], `the inner room hears something at {at}`)
end
for _, at in told[cabin].sounds do
    assert(at == "13,13,0" or consoles[at], `the closed cabin hears something at {at}`)
end
local fault = t.script_errors()[1]
assert(not fault, if fault then fault.file .. " " .. fault.why else "")
