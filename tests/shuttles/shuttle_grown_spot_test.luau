-- A courier that people have built onto, set down in the open, and sent home by its
-- panel after its berth's console is lost. It is as wide as they made it all the way.
local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local timings = t.content_module("shuttles/timings") :: any

-- Pad A of the shipped yard has room for a liner; a courier is three tiles wide on
-- either side and eleven long.
local GATE_X, GATE_Y, HALF, LENGTH = 10, 30, 4, 13
local WHOLE = 2 * (2 * HALF + 1) * LENGTH

local function moves(): { any }
    local mine: { any } = {}
    for _, row in spot.rows("region_moved") do
        mine[#mine + 1] = if row.placement == "arrivals" then row else nil
    end
    return mine
end

local function until_moved(count: number, limit_seconds: number): any
    for _ = 1, limit_seconds * t.tick_hz() do
        if #moves() >= count then
            break
        end
        t.run_ticks(1)
    end
    assert(#moves() == count, `{#moves()} trips, not {count}`)
    return moves()[count]
end

t.world_file("shuttle_yard.ron", 0, "free_build")
local caller, pilot = t.join(), t.join()
until_moved(2, 12 + bench.FLIGHT_SECONDS + 1)
t.run_seconds(3)
bench.stand(caller, GATE_X + 1, GATE_Y - 2)
bench.stand(pilot, GATE_X, GATE_Y + 4)
local function call(): ()
    bench.use(caller, GATE_X + 1, GATE_Y - 1, "berth_console")
end

-- In the air every tile that is free, and that the pads have room for, is floored.
local free: { { across: number, along: number, up: number } } = {}
for up = 0, 1 do
    for along = 0, LENGTH - 1 do
        for across = -HALF, HALF do
            if #t.composition(GATE_X + across, GATE_Y + along, up).components == 0 then
                free[#free + 1] = { across = across, along = along, up = up }
            end
        end
    end
end
call()
until_moved(3, 12)
t.run_ticks(2)
for _, cell in free do
    local pos = { x = bench.SKY_X + cell.across, y = bench.SKY_Y + cell.along, z = cell.up }
    t.staff_edit({ Turf = { pos = pos, preset = "plating" } }, pilot)
end
until_moved(4, bench.FLIGHT_SECONDS + 1)
t.run_seconds(3)

-- On the way down to pad A its pilot takes the helm, and sets it down in the snow.
call()
until_moved(5, 12)
t.run_seconds(2)
spot.steer(pilot)
spot.fly_to(pilot, 46)
t.messages(pilot)
local first = t.join()
bench.stand(first, GATE_X - HALF, 46 + 5)
local before = #spot.rows("lunatic/tfs:landing_warned")
spot.land(pilot)
local warned = spot.until_rows("lunatic/tfs:landing_warned", before + 1, 5)
assert(warned.fields.site == "spot_a" and tonumber(warned.fields.on_pad) == 1, "the one under the added row is told to run")
local down = until_moved(6, 14)
assert(down.cells == WHOLE, `{down.cells} cells land, not {WHOLE}`)
t.run_ticks(4)
assert(#spot.rows("lunatic/tfs:crushed") == 1, "and is crushed")

-- The console at pad A is lost. The panel sends the ship home.
t.run_seconds(8)
assert(t.destroy(assert(t.target_at(caller, GATE_X + 1, GATE_Y - 1, "berth_console"))) == nil)
t.run_seconds(1)
local x, y = t.pos(pilot)
local panel = t.target_at(pilot, x - 1, y - 1, "flight_panel")
assert(panel, "the panel is at hand")
t.messages(pilot)
t.click(pilot, x - 1, y - 1, panel)
t.run_ticks(2)
spot.heard(pilot, "flies home by its own panel")
local off = until_moved(7, 12)
assert(off.cells == WHOLE, `{off.cells} cells leave`)
local second = t.join()
bench.stand(second, GATE_X - HALF, GATE_Y + 5)
before = #spot.rows("lunatic/tfs:landing_warned")
warned = spot.until_rows("lunatic/tfs:landing_warned", before + 1, 10)
assert(warned.fields.site == "apron_a" and tonumber(warned.fields.on_pad) == 1, "told at the berth too")
local home = until_moved(8, 14)
assert(home.target_site == "apron_a" and home.cells == WHOLE, `{home.target_site} {home.cells}`)
assert(home.tick - warned.tick == timings.LANDING_WARNING_SECONDS * t.tick_hz(), "on its tick")
t.run_ticks(4)
assert(#spot.rows("lunatic/tfs:crushed") == 2, "and crushed")
for along = 0, LENGTH - 1 do
    assert(#t.composition(GATE_X - HALF, GATE_Y + along, 0).components > 0, `the row is whole at {along}`)
end
assert(#t.script_errors() == 0)
bench.smooth()
