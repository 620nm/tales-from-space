-- The shipped yard with both its ships under pilots, who set them down on the
-- open snow in the southwest (maps/shuttle_yard.ron).
local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local ui_controls = require("@helpers/ui_controls")

local pair = {}
export type Letter = "a" | "b"
-- A ship's hull on the ground: its first and last column and row.
export type Hull = { west: number, east: number, north: number, south: number }

-- The liner at rest in the open, and the courier right beside it.
pair.LINER = { x = 11, y = 50 }
pair.COURIER = { x = 19, y = 53 }

type Ship = {
    placement: string,
    -- The pilot's place at the ground berth, and a caller's with the console.
    seat: { x: number, y: number },
    call: { x: number, y: number, console_x: number, console_y: number },
    -- The middle of the hull on the ship's own map, and the hull's size.
    middle_y: number,
    half_width: number,
    half_length: number,
}
local SHIPS: { [Letter]: Ship } = {
    a = {
        placement = "arrivals",
        seat = { x = 10, y = 34 },
        call = { x = 11, y = 28, console_x = 11, console_y = 29 },
        middle_y = 15.5,
        half_width = 3,
        half_length = 5,
    },
    b = {
        placement = "departures",
        seat = { x = 30, y = 39 },
        call = { x = 29, y = 45, console_x = 29, console_y = 44 },
        middle_y = 16.5,
        half_width = 4,
        half_length = 6,
    },
}
local MIDDLE_X = 14.5

-- Every move of a ship so far.
function pair.moves(letter: Letter): { any }
    local found = {}
    for _, row in spot.rows("region_moved") do
        if row.placement == SHIPS[letter].placement then
            found[#found + 1] = row
        end
    end
    return found
end

function pair.until_moves(letter: Letter, count: number, limit_seconds: number): any
    for _ = 1, limit_seconds * t.tick_hz() do
        local all = pair.moves(letter)
        if #all >= count then
            return all[count]
        end
        t.run_ticks(1)
    end
    error(`{#pair.moves(letter)} of {count} moves of {letter} after {limit_seconds} s`)
end

function pair.stand(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(2)
end

-- Orders the ship from the console of its ground berth.
function pair.call(caller: number, letter: Letter): ()
    local at = SHIPS[letter].call
    pair.stand(caller, at.x, at.y)
    t.click(caller, at.console_x, at.console_y, assert(t.target_at(caller, at.console_x, at.console_y, "berth_console")))
end

-- Where the middle of a ship last came to rest in the air.
function pair.at(letter: Letter): { x: number, y: number, height: number }
    local moves = pair.moves(letter)
    local guest = assert(moves[#moves].arrival, "it flies").instance
    local pose: any = nil
    for _, row in spot.rows("chart_drive_ended") do
        pose = if row.guest == guest then row.at.pose else pose
    end
    local way = if pose.heading == 180 then -1 else 1
    return { x = pose.x + way * MIDDLE_X, y = pose.y + way * SHIPS[letter].middle_y, height = pose.height }
end

-- Takes the helm of the ship the pilot is aboard.
function pair.take(pilot: number): ()
    local x, y = t.pos(pilot)
    for dx = -3, 3 do
        for dy = -5, 5 do
            if t.target_at(pilot, x + dx, y + dy, "flight_panel") then
                t.click(pilot, x + dx, y + dy, assert(t.target_at(pilot, x + dx, y + dy, "flight_panel")))
                t.run_ticks(2)
                return
            end
        end
    end
    error(`no panel near {x},{y}`)
end

local function glide(pilot: number, letter: Letter, along: "x" | "y", to: number): ()
    -- The keys go by the cabin. The liner's is turned half round.
    local ahead: "east" | "south" | "west" | "north" = if along == "x"
        then (if letter == "b" then "west" else "east")
        elseif letter == "b" then "north"
        else "south"
    local back: "east" | "south" | "west" | "north" = if along == "x"
        then (if letter == "b" then "east" else "west")
        elseif letter == "b" then "south"
        else "north"
    for _ = 1, 60 do
        local now = pair.at(letter)
        local off = to + 0.5 - (if along == "x" then now.x else now.y)
        if math.abs(off) < 0.45 then
            return
        end
        t.hold_direction(pilot, if off > 0 then ahead else back)
        t.run_seconds(if math.abs(off) > 6 then 1 elseif math.abs(off) > 2 then 0.3 else 0.05)
        t.hold_direction(pilot)
        t.run_seconds(3)
    end
    error(`{letter} is never at {along} {to}: {pair.at(letter).x},{pair.at(letter).y}`)
end

-- Flies a ship until its middle is over a tile. The liner goes south first and the
-- courier west or east, so they do not meet on the way out.
function pair.fly_to(pilot: number, letter: Letter, to: { x: number, y: number }): ()
    for _, along in (if letter == "b" then { "y", "x" } else { "x", "y" }) :: { "x" | "y" } do
        glide(pilot, letter, along, if along == "x" then to.x else to.y)
    end
    t.run_seconds(1)
    t.messages(pilot)
end

function pair.hull(letter: Letter, middle: { x: number, y: number }): Hull
    local ship = SHIPS[letter]
    return {
        west = middle.x - ship.half_width,
        east = middle.x + ship.half_width,
        north = middle.y - ship.half_length,
        south = middle.y + ship.half_length,
    }
end

-- The ships named, or both, in the air under their pilots, the liner first.
function pair.aloft(letters: { Letter }?): (number, { [Letter]: number })
    t.world_file("shuttle_yard.ron", 0, "free_build")
    local caller = t.join()
    local pilots: { [Letter]: number } = { a = t.join(), b = t.join() }
    -- The courier comes down to its ground berth first.
    pair.stand(caller, 24, 27)
    pair.stand(pilots.a, 23, 27)
    pair.until_moves("a", 2, 40)
    t.run_seconds(4)
    for _, letter in letters or ({ "b", "a" } :: { Letter }) do
        local seat = SHIPS[letter].seat
        pair.stand(pilots[letter], seat.x, seat.y)
        local before = #pair.moves(letter)
        pair.call(caller, letter)
        pair.until_moves(letter, before + 1, 10)
        t.run_seconds(1)
        pair.take(pilots[letter])
        ui_controls.press(pilots[letter], "/act/climb")
        t.run_seconds(if letter == "b" then 9 else 5)
    end
    t.run_seconds(3)
    return caller, pilots
end

function pair.land(pilot: number): ()
    ui_controls.press(pilot, "/act/land")
    t.run_ticks(4)
end

-- Nothing went wrong that nobody asked for.
function pair.clean(): ()
    local fault = t.script_errors()[1]
    assert(not fault, if fault then fault.file .. " " .. fault.why else "")
end
pair.heard = spot.heard
pair.rows = spot.rows
pair.smooth = bench.smooth

return table.freeze(pair)
