-- A ship with a map of its own flies there and lands from there on time. Its
-- panel knows the trip all the while, and brings the ship home should the
-- console that keeps the trip be lost.
local bench = require("@helpers/shuttle_bench")
-- The trip and the backup landing both have to cross many short waits.
t.use_script_limits({ timer_delay_ceiling_secs = 1 })
local timings = t.content_module("shuttles/timings") :: any

local function until_moved(count: number, limit_seconds: number): any
    for _ = 1, limit_seconds * t.tick_hz() do
        if #t.ledger_rows("region_moved") >= count then
            break
        end
        t.run_ticks(1)
    end
    bench.clean()
    local rows = t.ledger_rows("region_moved")
    assert(#rows == count, `{#rows} moves after {limit_seconds} s, not {count}`)
    return rows[count]
end

local caller = bench.world("b", 9, 13)
local rider = t.join()
bench.stand(rider, 6, 25)
bench.stand(caller, 8, 19)

local function panel_says(): string
    local x, y = t.pos(rider)
    local panel = assert(t.target_at(rider, x, y - 1, "flight_panel"), "the panel is aboard")
    return table.concat(assert(t.examine(rider, x, y - 1, panel)).lines, " ")
end

-- The engines are heard aboard too, and sound does not leave a map.
local function heard(clip: string): boolean
    return table.find(t.sounds(rider), clip) ~= nil
end

-- The picture ends where the ship lands, on the tick before it does.
local function last_course(): any
    local rows = t.ledger_rows("chart_drive_ended")
    return rows[#rows]
end

local docked = panel_says()
bench.use(caller, 8, 20, "berth_console")
local launch = until_moved(1, 10)
assert(launch.arrival, "the ship flies on a map of its own")
local notice = table.concat(t.messages(rider), " ")
assert(string.find(notice, "The ship leaves in 5 s", 1, true), notice)
-- A wall on its berth stops neither the ship nor the sight of it.
assert(t.set_composition(9, 10, "wall", 2))
t.run_seconds(1)
assert(heard("shuttle_launch"), "the launch is heard aboard")
local flying = panel_says()
assert(flying ~= docked and string.find(flying, "Berth B", 1, true), `the panel knows its trip in flight: {flying}`)
assert(flying == bench.read(caller), "and says what the console says")
local landing = until_moved(2, bench.FLIGHT_SECONDS + 1)
assert(landing.arrival and landing.target_site == "terminal_b")
assert(landing.tick - launch.tick == (timings.CUE_SECONDS + bench.FLIGHT_SECONDS) * t.tick_hz(), "on time")
local down = last_course()
assert(down.ending == "arrived" and landing.tick - down.tick == 1, "the ship is seen to come down")
local pose = down.at.pose
assert(pose.x + 14 == 7 and pose.y + 10 == 6 and pose.height == 2, `right onto its berth, not {pose.x},{pose.y},{pose.height}`)
assert(#t.ledger_rows("chart_guest_removed") == 1, "and is not drawn in the air any more")
assert(heard("shuttle_arrive"), "the landing is heard aboard")
t.run_seconds(3)

-- On the way back the ground console is lost, and the trip with it.
bench.use(caller, 8, 20, "berth_console")
until_moved(3, 10)
t.run_seconds(1)
assert(t.destroy(assert(t.target_at(caller, 8, 20, "berth_console"))) == nil)
local home = until_moved(4, bench.FLIGHT_SECONDS + timings.RETRY_SECONDS + 1)
assert(home.arrival and home.target_site == "apron_b", "the panel lands the ship on the station's map")
local warnings = t.ledger_rows("lunatic/tfs:landing_warned")
assert(#warnings == 2 and home.tick == warnings[2].tick + 10 * t.tick_hz(), "the keeper also gives one full warning")
t.run_seconds(2 * timings.RETRY_SECONDS + 1)
until_moved(4, 0)
