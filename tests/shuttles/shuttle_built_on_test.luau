-- Whatever is built onto a ship in flight comes down with it, and no ship can be
-- built too big for its berths: the flight sites end where the hull's rectangle
-- does (maps/ship_flight.ron), and a build past that is refused.
local bench = require("@helpers/shuttle_bench")
local timings = t.content_module("shuttles/timings") :: any

local GATE_X, GATE_Y = 7, 21
local REFUSED = "That would stick out too far. There is no room to set it down that wide."

type Spot = { x: number, y: number, z: number }
type Ship = { letter: string, width: number, length: number, first: "apron" | "terminal", turned: boolean, space: boolean }

-- The courier starts at a terminal that is turned, the liner at the apron. The
-- courier flies over a planet, the liner in space.
local SHIPS: { Ship } = {
    { letter = "a", width = 7, length = 11, first = "terminal", turned = true, space = false },
    { letter = "b", width = 9, length = 13, first = "apron", turned = false, space = true },
}

local function moves(): { any }
    return t.ledger_rows("region_moved") :: any
end

local function until_moved(count: number, limit_seconds: number): any
    local waited = 0
    while #moves() < count and waited < limit_seconds * t.tick_hz() do
        t.run_ticks(1)
        waited += 1
    end
    bench.clean()
    assert(#moves() == count, `{#moves()} moves, not {count}`)
    return moves()[count]
end

local function built(x: number, y: number, z: number): boolean
    return #t.composition(x, y, z).components > 0
end

-- Lay a preset on the map the rider flies on, at a tile named by its place at
-- the apron. Answers whether it was taken.
local function lay(rider: number, spot: Spot, preset: string): boolean
    local x, y = bench.aloft(spot.x, spot.y)
    local ok = pcall(t.staff_edit, { Turf = { pos = { x = x, y = y, z = spot.z }, preset = preset } }, rider)
    return ok
end

for _, ship in SHIPS do
    local half = (ship.width - 1) // 2
    local caller = bench.world(ship.letter, ship.width, ship.length, { terminal_faces_east = ship.turned, space = ship.space })
    local trips = 0
    if ship.first == "terminal" then
        until_moved(2, 12 + bench.FLIGHT_SECONDS + 1)
        trips = 2
        t.run_seconds(3)
    end
    local rider = t.join()
    t.staff_edit({ Move = { target = t.body_id(rider), pos = { x = GATE_X, y = 24, z = 0 } } })
    t.run_ticks(2)

    -- Every tile of the ship's rectangle it does not cover, and all round it.
    local free: { Spot }, outside: { Spot } = {}, {}
    for z = 0, 1 do
        for y = GATE_Y - 1, GATE_Y + ship.length do
            for x = GATE_X - half - 1, GATE_X + half + 1 do
                if math.abs(x - GATE_X) > half or y < GATE_Y or y >= GATE_Y + ship.length then
                    outside[#outside + 1] = { x = x, y = y, z = z }
                elseif not built(x, y, z) then
                    free[#free + 1] = { x = x, y = y, z = z }
                end
            end
        end
    end
    assert(#free > 0, "the hull leaves room in its rectangle")

    bench.use(rider, 6, 24, "flight_panel")
    local launch = until_moved(trips + 1, 12)
    t.run_ticks(2)
    for _, spot in free do
        assert(lay(rider, spot, "plating"), `room for ({spot.x},{spot.y},{spot.z})`)
    end
    for _, spot in outside do
        assert(not lay(rider, spot, "plating"), `nothing at ({spot.x},{spot.y},{spot.z})`)
    end

    -- By hand it is the same. The side of the hull is taken out for a way to the
    -- edge, and nothing is spent on a floor that cannot be.
    local side: Spot = { x = GATE_X - half, y = 26, z = 0 }
    assert(lay(rider, side, "plating"))
    local x, y = bench.aloft(side.x, side.y)
    t.staff_edit({ Move = { target = t.body_id(rider), pos = { x = x, y = y, z = 0 } } }, rider)
    t.run_ticks(2)
    local rods = t.give(rider, "rod")
    local before = t.stack_count(rods)
    t.messages(rider)
    t.click_tile(rider, x - 1, y)
    t.run_ticks(2)
    assert(table.find(t.messages(rider), REFUSED), "the builder reads why")
    assert(t.stack_count(rods) == before, "and keeps the rods")
    -- Inside the rectangle a hole can be cut and closed again.
    assert(lay(rider, { x = side.x + 1, y = side.y, z = 0 }, "bare"))
    -- At once: a tick later the air rushing out has the builder by the feet.
    t.run_ticks(1)
    t.click_tile(rider, x + 1, y)
    t.run_ticks(2)
    assert(t.stack_count(rods) == before - 1, "a rod goes into the lattice")

    -- The ship's own floor is torn out behind the cabin panel's back.
    local torn: { Spot } = {}
    for dy = 6, 8 do
        torn[#torn + 1] = { x = GATE_X, y = GATE_Y + dy, z = 0 }
        assert(lay(rider, torn[#torn], "bare"))
    end

    local landing = until_moved(trips + 2, bench.FLIGHT_SECONDS + 1)
    assert(landing.target_site == "terminal_" .. ship.letter)
    assert(landing.tick - launch.tick == (timings.CUE_SECONDS + bench.FLIGHT_SECONDS) * t.tick_hz(), "on time")
    local whole = 2 * ship.width * ship.length
    assert(landing.cells == whole, `{landing.cells} cells land, not {whole}`)
    for _, spot in free do
        local dx, dy = spot.x - GATE_X, spot.y - GATE_Y
        local at_x, at_y = GATE_X + dx, 6 + dy
        if ship.turned then
            at_x, at_y = 13 - dy, 12 + dx
        end
        assert(built(at_x, at_y, 2 + spot.z), `({spot.x},{spot.y},{spot.z}) is aboard`)
    end

    -- And back down, from the panel or by its timetable.
    t.run_seconds(3)
    bench.use(caller, 8, 20, "berth_console")
    until_moved(trips + 3, 20)
    local home = until_moved(trips + 4, bench.FLIGHT_SECONDS + 1)
    assert(home.target_site == "apron_" .. ship.letter and home.cells == whole)
    for _, spot in free do
        assert(built(spot.x, spot.y, spot.z), `({spot.x},{spot.y},{spot.z}) is home`)
    end
    for _, spot in torn do
        assert(not built(spot.x, spot.y, spot.z), "the hole flies too")
    end
    assert(#t.script_errors() == 0)
end
