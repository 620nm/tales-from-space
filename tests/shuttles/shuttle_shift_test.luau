-- The departure flight and the end of the shift share the first crew spawn's clock.
local bench = require("@helpers/shuttle_bench")

local NOTICE = "The departure shuttle will arrive in 5 minutes."
local crew = bench.world("b", 9, 13, { mode = "space_station", space = true })
local hz = t.tick_hz()
assert(t.prepare(crew, { name = "Ada Captain", choices = { ranked = { "captain" }, fallback = false } }))
assert(t.ready(crew))
t.preparation_steps(120 * hz)
assert(t.round_status().phase == "playing")
local spawn = assert(t.ledger_rows("MindSeated")[1], "the lobby seated the captain")
assert(spawn.body == t.body_id(crew))

local function before(minute: number): ()
    local due = spawn.tick + minute * 60 * hz
    local left = due - 1 - t.now()
    t.run_seconds(left // hz)
    t.run_ticks(left % hz)
    assert(t.now() == due - 1, `one tick before minute {minute}`)
end

local function notices(): number
    local count = 0
    for _, line in t.messages(crew) do
        if string.find(line, NOTICE, 1, true) then
            count += 1
        end
    end
    return count
end

-- Both berths are open space until the ship brings its deck and bow hatch.
before(50)
assert(#t.composition(7, 6, 2).components > 0 and not t.door_at(7, 21), "B waits at the terminal")
assert(notices() == 0, "no early departure announcement")
t.tick()
assert(notices() == 1, "the crew gets five minutes of notice")

before(55)
assert(not t.door_at(7, 21), "the pad is still empty")
t.tick()
assert(t.door_at(7, 21), "B docks at minute 55")
local warnings = t.ledger_rows("lunatic/tfs:landing_warned")
assert(#warnings == 1 and warnings[1].tick == t.now() - 10 * hz, "B gives a full warning on the shift clock")

before(58)
assert(t.door_at(7, 21), "B stays for the full boarding window")
t.tick()
assert(not t.door_at(7, 21), "B leaves at minute 58")
local moves = t.ledger_rows("region_moved")
assert(#moves >= 2, "the flight log records docking and takeoff")
local dock, launch = moves[#moves - 1], moves[#moves]
assert(dock.placement == "departures" and dock.from_site == "flight" and dock.target_site == "apron_b")
assert(launch.placement == "departures" and launch.from_site == "apron_b" and launch.target_site == "flight")
assert(dock.tick == spawn.tick + 55 * 60 * hz and launch.tick == spawn.tick + 58 * 60 * hz)

before(60)
assert(t.round_status().phase == "playing", "the round continues after takeoff")
t.tick()
assert(t.round_status().phase == "ending", "the shift ends at minute 60")
assert(notices() == 0, "the departure announcement does not repeat")
local requests = t.ledger_rows("RoundEndRequested")
assert(#requests == 1 and requests[1].applied == true and requests[1].grace_seconds == 0, "one immediate end")
assert(requests[1].tick == spawn.tick + 60 * 60 * hz)
bench.clean()
