-- A liner that its pilot has flown out over the open ground south of its berth.
local bench = require("@helpers/shuttle_bench")
local ui_controls = require("@helpers/ui_controls")
local spot = {}
-- Where its gate comes down, and a tile in the middle of its deck there.
spot.X, spot.Y = 7, 36
spot.UNDER_X, spot.UNDER_Y = 7, 41

function spot.rows(event: string): { any }
    return t.ledger_rows(event) :: any
end

function spot.until_rows(event: string, count: number, limit_seconds: number): any
    for _ = 1, limit_seconds * t.tick_hz() do
        local all = spot.rows(event)
        if #all >= count then
            return all[count]
        end
        t.run_ticks(1)
    end
    error(`{#spot.rows(event)} of {count} {event} after {limit_seconds} s`)
end

function spot.heard(player: number, words: string): ()
    local said = table.concat(t.messages(player), " ")
    assert(string.find(said, words, 1, true), `{words}: {said}`)
end

local function pose(): any
    local all = spot.rows("chart_drive_ended")
    return all[#all].at.pose
end
spot.pose = pose

-- Flies until the ship hangs still with its gate over the row `y`, to a tile or to
-- `within` one: with less than a half it sets down on that very row. In a cabin
-- that points east, "east" is south on the map below.
function spot.fly_to(pilot: number, over_y: number, within: number?): ()
    for _ = 1, 30 do
        local now = pose()
        local turned = now.heading == 90
        local off = over_y - (now.y + (if turned then bench.SKY_X else bench.SKY_Y))
        if math.abs(off) < (within or 1) then
            t.run_seconds(2)
            return
        end
        t.hold_direction(pilot, if turned then (if off > 0 then "east" else "west") elseif off > 0 then "south" else "north")
        t.run_seconds(if math.abs(off) > 6 then 1 else 0.3)
        t.hold_direction(pilot)
        t.run_seconds(3)
    end
    error(`never over {over_y}: {pose().y}`)
end

-- Takes the helm of a ship in flight and brings it over the spot, high up.
function spot.steer(pilot: number): ()
    local x, y = t.pos(pilot)
    local panel: any, dx, dy = nil, 0, 0
    for row = -2, 2 do
        for column = -2, 2 do
            local found = t.target_at(pilot, x + column, y + row, "flight_panel")
            if found then
                panel, dx, dy = found, column, row
            end
        end
    end
    assert(panel, "a panel within reach")
    t.click(pilot, x + dx, y + dy, panel)
    t.run_seconds(4)
    ui_controls.press(pilot, "/act/climb")
    t.run_seconds(8)
    spot.fly_to(pilot, spot.Y)
    t.messages(pilot)
end

-- The caller stands in the hall, the pilot at the panel.
function spot.aloft(setup: bench.Setup?): (number, number)
    local caller = bench.world("b", 9, 13, setup)
    local pilot = t.join()
    bench.stand(pilot, 7, 25)
    bench.use(caller, 8, 20, "berth_console")
    spot.until_rows("region_moved", 1, 10)
    t.run_seconds(2)
    spot.steer(pilot)
    return caller, pilot
end

-- All that the panel shows its pilot.
function spot.panel(pilot: number): any
    return ui_controls.state(pilot, "helm").data
end

-- What the panel says of the ground below, and on which side something is.
function spot.below(pilot: number): (string?, string?)
    local view: any = ui_controls.state(pilot, "helm").data
    return view.site, view.site_side
end

function spot.land(pilot: number): ()
    ui_controls.press(pilot, "/act/land")
    t.run_ticks(4)
end

return table.freeze(spot)
