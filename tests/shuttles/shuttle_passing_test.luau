local ui_controls = require("@helpers/ui_controls")

-- Two ships steered over the shuttle yard, across each other's way: one over the
-- other, and then at one height.
t.world_file("shuttle_yard.ron", 0, "free_build")
local caller = t.join()
local pilots = { a = t.join(), b = t.join() }
type Letter = "a" | "b"
type Pose = { x: number, y: number, height: number }
t.run_seconds(1)

local function rows(event: string): { any }
    return t.ledger_rows(event) :: any
end

local function stand(player: number, x: number, y: number, z: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = z } } })
    t.run_ticks(2)
end

-- The courier waits upstairs for its first departure, the liner at pad B with its
-- bow south. So its pilot sees the yard the other way round.
stand(pilots.a, 10, 13, 2)
stand(pilots.b, 30, 39, 0)
stand(caller, 29, 45, 0)
t.click(caller, 29, 44, (assert(t.target_at(caller, 29, 44, "berth_console"))))

local flights: { [string]: number } = {}
local function take(letter: Letter, placement: string): ()
    for _ = 1, 20 * t.tick_hz() do
        for _, moved in rows("region_moved") do
            if moved.placement == placement then
                flights[letter] = moved.arrival.instance
            end
        end
        if flights[letter] then
            break
        end
        t.run_ticks(1)
    end
    assert(flights[letter], `{placement} takes off`)
    t.run_seconds(0.5)
    local pilot = pilots[letter]
    local x, y = t.pos(pilot)
    t.messages(pilot)
    t.click(pilot, x - 1, y - 1, (assert(t.target_at(pilot, x - 1, y - 1, "flight_panel"))))
    t.run_ticks(2)
    local said = table.concat(t.messages(pilot), " ")
    assert(string.find(said, "You have the helm", 1, true), said)
end

-- Where the middle of a ship last was when an order ended.
local MIDDLE: { [Letter]: { x: number, y: number } } = { a = { x = 14.5, y = 15.5 }, b = { x = 14.5, y = 16.5 } }
local function middle(letter: Letter): Pose
    local found: Pose? = nil
    for _, row in rows("chart_drive_ended") do
        if row.guest == flights[letter] then
            local way = if row.at.pose.heading == 180 then -1 else 1
            found = {
                x = row.at.pose.x + way * MIDDLE[letter].x,
                y = row.at.pose.y + way * MIDDLE[letter].y,
                height = row.at.pose.height,
            }
        end
    end
    return assert(found)
end

local function contacts(): number
    local met = 0
    for _, row in rows("chart_drive_ended") do
        if row.ending == "contact" then
            met += 1
        end
    end
    return met
end

take("b", "departures")
take("a", "arrivals")
-- The courier comes over the hall to the pads, high up. The liner stays low.
ui_controls.press(pilots.a, "/act/climb")
ui_controls.press(pilots.b, "/act/climb")
t.run_seconds(2)
ui_controls.press(pilots.b, "/act/descend")
t.run_seconds(5)
t.hold_direction(pilots.a, "south")
t.run_seconds(2.75)
t.hold_direction(pilots.a)
t.run_seconds(4)
ui_controls.press(pilots.a, "/act/stop")
t.run_seconds(1)
local high, low = middle("a"), middle("b")
assert(math.abs(high.y - low.y) < 6 and high.height - low.height > 3, `courier {high.y} at {high.height}, liner {low.y} at {low.height}`)
assert(contacts() == 0)

-- One above the other they change sides and neither slows. The courier stops over
-- pad B, short of the tanker's.
t.hold_direction(pilots.a, "east")
t.hold_direction(pilots.b, "east")
t.run_seconds(4)
t.hold_direction(pilots.a)
t.run_seconds(1)
t.hold_direction(pilots.b)
t.run_seconds(1)
assert(middle("a").x > middle("b").x + 15, `they have changed sides, {middle("a").x} and {middle("b").x}`)
assert(contacts() == 0, "and met nothing")

-- At one height both stop short, and everybody is told why.
ui_controls.press(pilots.a, "/act/descend")
t.run_seconds(10)
assert(math.abs(middle("a").height - middle("b").height) < 0.05, `{middle("a").height} and {middle("b").height}`)
t.messages(pilots.a)
t.messages(pilots.b)
t.hold_direction(pilots.a, "west")
t.hold_direction(pilots.b, "west")
t.run_seconds(5)
assert(contacts() == 2, `both stop, not {contacts()}`)
local gap = middle("a").x - middle("b").x
assert(gap >= 8 and gap < 9.5, `the hulls stand side by side, {gap} tiles from middle to middle`)
for _, pilot in pilots do
    local said = table.concat(t.messages(pilot), " ")
    assert(string.find(said, "Another ship is in the way", 1, true), said)
end
for _, at in { { x = 11, y = 29, near = 28 }, { x = 29, y = 44, near = 45 } } do
    stand(caller, at.x, at.near, 0)
    local console = assert(t.target_at(caller, at.x, at.y, "berth_console"))
    local told = table.concat(assert(t.examine(caller, at.x, at.y, console)).lines, " ")
    assert(string.find(told, "stopped short of another ship", 1, true), told)
end

-- Neither is stuck: once both pilots let go, both land.
ui_controls.press(pilots.a, "/act/release")
ui_controls.press(pilots.b, "/act/release")
t.run_seconds(32)
local landed = 0
for _, moved in rows("region_moved") do
    if moved.target_site ~= "flight" and moved.placement ~= "tanker" then
        landed += 1
    end
end
assert(landed == 2, `{landed} ships came down`)
assert(#rows("region_move_refused") == 0)
local fault = t.script_errors()[1]
assert(not fault, if fault then fault.file .. " " .. fault.why else "")
