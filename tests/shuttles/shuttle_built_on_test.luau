-- Whatever is built onto a ship in flight comes down with it and flies again. It
-- goes as far as both berths have room (`fits` in dispatch.luau), so a build
-- that would keep a ship from ever landing is refused, on any map.
local bench = require("@helpers/shuttle_bench")
local timings = t.content_module("shuttles/timings") :: any

local REFUSED = "That would stick out too far. There is no room to set it down that wide."

-- A berth's gate tile and the way aft from it.
type Berth = { x: number, y: number, z: number, aft_x: number, aft_y: number }
-- A tile of a ship: to starboard of its gate, aft of it, and up.
type Spot = { across: number, along: number, up: number }
type Case = {
    name: string,
    letter: string,
    world: () -> (),
    apron: Berth,
    terminal: Berth,
    -- The outline the ship was drawn with, and what its berths have room for.
    drawn: { half: number, length: number },
    room: { half: number, length: number },
    -- The first trip, from the terminal by itself, is waited for.
    comes_down: boolean,
}

local function yard(): ()
    t.world_file("shuttle_yard.ron", 0, "free_build")
end

local SMALL, LARGE = { half = 3, length = 11 }, { half = 4, length = 13 }
local CASES: { Case } = {
    {
        name = "a courier with room at both pads",
        letter = "a",
        world = yard,
        apron = { x = 10, y = 30, z = 0, aft_x = 0, aft_y = 1 },
        terminal = { x = 10, y = 9, z = 2, aft_x = 0, aft_y = 1 },
        drawn = SMALL,
        room = LARGE,
        comes_down = true,
    },
    {
        name = "a liner whose pad points south",
        letter = "b",
        world = yard,
        apron = { x = 30, y = 43, z = 0, aft_x = 0, aft_y = -1 },
        terminal = { x = 20, y = 9, z = 2, aft_x = 0, aft_y = 1 },
        drawn = LARGE,
        room = LARGE,
        comes_down = false,
    },
    {
        name = "a courier with small pads, one of them turned east",
        letter = "a",
        world = function(): ()
            bench.world("a", 7, 11, { terminal_faces_east = true })
        end,
        apron = { x = 7, y = 21, z = 0, aft_x = 0, aft_y = 1 },
        terminal = { x = 13, y = 12, z = 2, aft_x = -1, aft_y = 0 },
        drawn = SMALL,
        room = SMALL,
        comes_down = true,
    },
}
local ALOFT: Berth = { x = 14, y = 10, z = 0, aft_x = 0, aft_y = 1 }

local function lies(berth: Berth, spot: Spot): (number, number, number)
    return berth.x + spot.across * berth.aft_y + spot.along * berth.aft_x,
        berth.y - spot.across * berth.aft_x + spot.along * berth.aft_y,
        berth.z + spot.up
end

local function built(berth: Berth, spot: Spot): boolean
    local x, y, z = lies(berth, spot)
    return #t.composition(x, y, z).components > 0
end

local function stand(player: number, berth: Berth, across: number, along: number, viewer: number?): ()
    local x, y, z = lies(berth, { across = across, along = along, up = 0 })
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = z } } }, viewer)
    t.run_ticks(2)
end

-- The trips of the ship under test. The yard's other ship flies as it likes.
local function moves(case: Case): { any }
    local mine: { any } = {}
    for _, row in t.ledger_rows("region_moved") :: any do
        if row.placement == (if case.letter == "a" then "arrivals" else "departures") then
            mine[#mine + 1] = row
        end
    end
    return mine
end

local function until_moved(case: Case, count: number, limit_seconds: number): any
    local waited = 0
    while #moves(case) < count and waited < limit_seconds * t.tick_hz() do
        t.run_ticks(1)
        waited += 1
    end
    bench.clean()
    local rows = moves(case)
    assert(#rows == count, `{case.name}: {#rows} trips, not {count}`)
    return rows[count]
end

-- Lays a preset on the ship in the air. Answers whether it was taken.
local function lay(rider: number, spot: Spot, preset: string): boolean
    local x, y, z = lies(ALOFT, spot)
    local ok = pcall(t.staff_edit, { Turf = { pos = { x = x, y = y, z = z }, preset = preset } }, rider)
    return ok
end

-- By hand it is the same as by an edit. The builder stands on the bow, outside
-- the hull, beside the one corner left open. A rod past the edge is refused with a
-- reason and not spent, and one in the corner holds.
local CORNER: Spot = { across = -3, along = 0, up = 0 }
local function by_hand(rider: number): ()
    stand(rider, ALOFT, CORNER.across + 1, 0, rider)
    local x, y = lies(ALOFT, CORNER)
    local rods = t.give(rider, "rod")
    local before = t.stack_count(rods)
    t.messages(rider)
    t.click_tile(rider, x + 1, y - 1)
    t.run_ticks(2)
    assert(table.find(t.messages(rider), REFUSED), "the builder reads why")
    assert(t.stack_count(rods) == before, "and keeps the rods")
    t.click_tile(rider, x, y)
    t.run_ticks(2)
    assert(t.stack_count(rods) == before - 1, "a rod goes into the corner")
end

for _, case in CASES do
    case.world()
    local caller, rider = t.join(), t.join()
    local trips = 0
    if case.comes_down then
        until_moved(case, 2, 12 + bench.FLIGHT_SECONDS + 1)
        trips = 2
    end
    t.run_seconds(3)
    stand(caller, case.apron, 1, -2)
    stand(rider, case.apron, 0, 3)
    local function call(): ()
        local x, y = lies(case.apron, { across = 1, along = -1, up = 0 })
        bench.use(caller, x, y, "berth_console")
    end

    local half, length = case.room.half, case.room.length
    local free: { Spot }, outside: { Spot } = {}, {}
    for up = 0, 1 do
        for along = -1, length do
            for across = -half - 1, half + 1 do
                local spot: Spot = { across = across, along = along, up = up }
                if math.abs(across) > half or along < 0 or along >= length then
                    outside[#outside + 1] = spot
                elseif not built(case.apron, spot) then
                    free[#free + 1] = spot
                end
            end
        end
    end

    call()
    local launch = until_moved(case, trips + 1, 12)
    local limits = launch.room
    assert((limits == nil) == (case.room == LARGE), `{case.name}: the row says when a pad is too small`)
    if limits then
        assert(limits.cells == 2 * 7 * 11 and #limits.limited_by == 2, "and names the pads")
        assert(limits.limited_by[1].site == "apron_a" and limits.limited_by[2].site == "terminal_a")
    end
    t.run_ticks(2)
    local small = case.room == SMALL
    for _, spot in free do
        if small and spot.across == CORNER.across and spot.along == CORNER.along and spot.up == CORNER.up then
            continue
        end
        assert(lay(rider, spot, "plating"), `{case.name}: room at {spot.across},{spot.along},{spot.up}`)
    end
    for _, spot in outside do
        assert(not lay(rider, spot, "plating"), `{case.name}: none at {spot.across},{spot.along},{spot.up}`)
    end
    if small then
        by_hand(rider)
    end
    -- The ship's own floor is torn out behind the seats.
    local torn: { Spot } = {}
    for along = 6, 8 do
        torn[#torn + 1] = { across = 0, along = along, up = 0 }
        assert(lay(rider, torn[#torn], "bare"))
    end

    local whole = 2 * (2 * half + 1) * length
    local function down(count: number, left: any, berth: Berth, site: string): ()
        local landing = until_moved(case, count, bench.FLIGHT_SECONDS + 1)
        assert(landing.target_site == site .. "_" .. case.letter)
        assert(landing.tick - left.tick == (timings.CUE_SECONDS + bench.FLIGHT_SECONDS) * t.tick_hz(), `{case.name}: on time`)
        assert(landing.cells == whole, `{case.name}: {landing.cells} cells land, not {whole}`)
        for _, spot in free do
            assert(built(berth, spot), `{case.name}: {spot.across},{spot.along},{spot.up} is aboard at the {site}`)
        end
    end
    down(trips + 2, launch, case.terminal, "terminal")

    -- On the way home somebody stands on the pad, under the outermost row of what
    -- was built. That is the ship as much as the rest of it is.
    t.run_seconds(3)
    call()
    local back = until_moved(case, trips + 3, 20)
    local lookout = t.join()
    stand(lookout, case.apron, -half, 5)
    down(trips + 4, back, case.apron, "apron")
    t.run_seconds(1)
    local warned = t.ledger_rows("lunatic/tfs:landing_warned") :: any
    assert(warned[#warned].fields.on_pad == "1", `{case.name}: the one under the room is told to run`)
    local crushed = t.ledger_rows("lunatic/tfs:crushed") :: any
    assert(#crushed == 1, `{case.name}: and is crushed, {#crushed} rows`)
    for _, spot in torn do
        assert(not built(case.apron, spot), "the hole flies too")
    end

    -- And up again, whole.
    t.run_seconds(3)
    call()
    local again = until_moved(case, trips + 5, 20)
    assert(again.cells == whole)
    if case.drawn ~= case.room then
        -- A landing that has lost its console (keeper.luau) covers as much.
        down(trips + 6, again, case.terminal, "terminal")
        t.run_seconds(3)
        call()
        local last = until_moved(case, trips + 7, 20)
        local second = t.join()
        stand(second, case.apron, -half, 5)
        t.run_seconds(bench.FLIGHT_SECONDS - timings.LANDING_WARNING_SECONDS + 3)
        local x, y = lies(case.apron, { across = 1, along = -1, up = 0 })
        assert(t.destroy(assert(t.target_at(caller, x, y, "berth_console"))) == nil)
        down(trips + 8, last, case.apron, "apron")
        t.run_seconds(1)
        assert(#(t.ledger_rows("lunatic/tfs:crushed") :: any) == 2, `{case.name}: without a console too`)
    end
    assert(#t.script_errors() == 0)
end
