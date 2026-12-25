-- A ship that people have built onto, on every side, is saved with its map and
-- loaded again. It is known for the ship it is, launches, lands, and is as wide as
-- it was. Saving widens the drawing of such a ship, so a tile counted from the
-- drawing's corner would be another one afterwards.
local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")

-- Every pad here has room for a liner. The two ships are three tiles wide on either
-- side and eleven long.
local HALF, LENGTH = 4, 13
local WHOLE = 2 * (2 * HALF + 1) * LENGTH

type Cell = { across: number, along: number, up: number }
type Case = { placement: string, letter: string, x: number, y: number, world: () -> () }

local COURIER: Case = {
    placement = "arrivals",
    letter = "a",
    x = 10,
    y = 30,
    world = function(): ()
        t.world_file("shuttle_yard.ron", 0, "free_build")
    end,
}
local TANKER: Case = {
    placement = "tanker",
    letter = "c",
    x = 7,
    y = 21,
    world = function(): ()
        bench.world("c", 2 * HALF + 1, LENGTH)
    end,
}

local function moves(case: Case): { any }
    local mine: { any } = {}
    for _, row in spot.rows("region_moved") do
        mine[#mine + 1] = if row.placement == case.placement then row else nil
    end
    return mine
end

local function until_moved(case: Case, count: number, limit_seconds: number): any
    for _ = 1, limit_seconds * t.tick_hz() do
        if #moves(case) >= count then
            break
        end
        t.run_ticks(1)
    end
    local made = moves(case)
    assert(#made == count, `{case.placement}: {#made} trips, not {count}`)
    return made[count]
end

local function call(case: Case, caller: number): ()
    bench.stand(caller, case.x + 1, case.y - 2)
    bench.use(caller, case.x + 1, case.y - 1, "berth_console")
end

-- Brings the ship to its lower pad and has every tile it has room for floored in
-- the air. Answers what was added once it is down at the upper one.
local function build_onto(case: Case): { Cell }
    case.world()
    local caller, builder = t.join(), t.join()
    until_moved(case, 2, 60)
    t.run_seconds(3)
    local added: { Cell } = {}
    for up = 0, 1 do
        for along = 0, LENGTH - 1 do
            for across = -HALF, HALF do
                if #t.composition(case.x + across, case.y + along, up).components == 0 then
                    added[#added + 1] = { across = across, along = along, up = up }
                end
            end
        end
    end
    bench.stand(builder, case.x, case.y + 4)
    call(case, caller)
    until_moved(case, 3, 30)
    t.run_ticks(2)
    for _, cell in added do
        local pos = { x = bench.SKY_X + cell.across, y = bench.SKY_Y + cell.along, z = cell.up }
        t.staff_edit({ Turf = { pos = pos, preset = "plating" } }, builder)
    end
    assert(until_moved(case, 4, bench.FLIGHT_SECONDS + 1).cells == WHOLE)
    return added
end

local function reload(): number
    t.world(t.saved_map(), 0, "free_build")
    local player = t.join()
    -- The services start.
    t.run_seconds(1)
    return player
end

-- One trip after a load, from launch to landing.
local function trip(case: Case, launch: number, site: string): ()
    local left = until_moved(case, launch, 60)
    assert(left.cells == WHOLE, `{case.placement}: {left.cells} cells leave, not {WHOLE}`)
    local landed = until_moved(case, launch + 1, bench.FLIGHT_SECONDS + 1)
    assert(landed.target_site == `{site}_{case.letter}`, tostring(landed.target_site))
    assert(landed.cells == WHOLE, `{case.placement}: {landed.cells} cells land, not {WHOLE}`)
end

-- Saved at the upper berth, the courier comes down by itself as at the start of any
-- round, on somebody who stands under the added row. Saved on the pad, it is called.
local added = build_onto(COURIER)
t.run_seconds(3)
bench.stand(reload(), COURIER.x - HALF, COURIER.y + 5)
trip(COURIER, 1, "apron")
t.run_seconds(3)
local crushed = spot.rows("lunatic/tfs:crushed")
assert(#crushed == 1, `{#crushed} crushed`)
assert(crushed[1].fields.ship == "courier", `it is a courier, not a {crushed[1].fields.ship}`)
for _, cell in added do
    local x, y = COURIER.x + cell.across, COURIER.y + cell.along
    assert(#t.composition(x, y, cell.up).components > 0, `{x},{y},{cell.up} is still there`)
end
call(COURIER, reload())
trip(COURIER, 1, "terminal")
assert(#t.script_errors() == 0)

-- The tanker is the only ship of its service. Taken for none, it never leaves.
build_onto(TANKER)
until_moved(TANKER, 6, 60)
t.run_seconds(3)
call(TANKER, reload())
trip(TANKER, 1, "terminal")
trip(TANKER, 3, "apron")
assert(#t.script_errors() == 0)
