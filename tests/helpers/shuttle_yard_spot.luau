-- The shipped yard with its liner, which points south at berth B, flown out by a
-- pilot over the snow south of the courier's pad.
local spot = require("@helpers/shuttle_spot")
local ui_controls = require("@helpers/ui_controls")

local yard = {}
-- Around the middle of the liner once it is down there, in snow the hall and the
-- courier leave free.
yard.X, yard.Y = 11, 50

local function lies(): (number, number)
    local ship: any, pose: any = nil, nil
    -- The courier and the tanker fly here, too, on maps of their own.
    for _, row in spot.rows("region_moved") do
        if row.placement == "departures" and row.target_site == "flight" then
            ship = row.arrival.instance
        end
    end
    for _, row in spot.rows("chart_drive_ended") do
        pose = if row.guest == ship then row.at.pose else pose
    end
    -- The gate on the ship's map is at 14.5, 10.5 and the deck's middle six rows on.
    return pose.x - 14.5, pose.y - 16.5
end

local function glide(pilot: number, along: "x" | "y", to: number): ()
    for _ = 1, 40 do
        local x, y = lies()
        local off = to - (if along == "x" then x else y)
        if math.abs(off) < 1 then
            return
        end
        -- The keys go by the cabin, which is turned half round.
        t.hold_direction(pilot, if along == "x" then (if off > 0 then "west" else "east") elseif off > 0 then "north" else "south")
        t.run_seconds(if math.abs(off) > 6 then 1 else 0.3)
        t.hold_direction(pilot)
        t.run_seconds(3)
    end
    error(`never at {along} {to}`)
end

-- Flies the liner until its middle is over a tile.
function yard.fly_to(pilot: number, x: number, y: number): ()
    glide(pilot, "x", x)
    glide(pilot, "y", y)
    t.run_seconds(2)
    t.messages(pilot)
end

function yard.stand(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(2)
end

-- Flies the liner from berth B until it is over the spot, with the caller at pad A.
function yard.fly_out(caller: number, pilot: number): ()
    yard.stand(pilot, 30, 39)
    yard.stand(caller, 29, 45)
    local moved = #spot.rows("region_moved")
    t.click(caller, 29, 44, assert(t.target_at(caller, 29, 44, "berth_console")))
    t.run_seconds(7)
    assert(#spot.rows("region_moved") > moved, "the liner is off")
    yard.stand(caller, 11, 28)
    local x, y = t.pos(pilot)
    for dx = -3, 3 do
        for dy = -3, 3 do
            local panel = t.target_at(pilot, x + dx, y + dy, "flight_panel")
            if panel then
                yard.stand(pilot, x + dx + 1, y + dy + 1)
                t.click(pilot, x + dx, y + dy, assert(t.target_at(pilot, x + dx, y + dy, "flight_panel")))
                t.run_seconds(4)
                ui_controls.press(pilot, "/act/climb")
                t.run_seconds(9)
                yard.fly_to(pilot, yard.X, yard.Y)
                return
            end
        end
    end
    error(`no panel near {x},{y}`)
end

-- Someone at the console of pad A, and the pilot over the spot.
function yard.aloft(): (number, number)
    t.world_file("shuttle_yard.ron", 0, "free_build")
    local caller, pilot = t.join(), t.join()
    t.run_seconds(1)
    yard.fly_out(caller, pilot)
    return caller, pilot
end

return table.freeze(yard)
