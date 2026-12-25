local bench = require("@helpers/shuttle_bench")

-- The outside picture on the cabin panel is what somebody out in the air would
-- see. A ship on its timetable flies through whatever stands in its way, here a
-- closed room over the pad. A pilot who takes the helm in the middle of it is
-- shown the roof, or the air beside a room with nothing but its roof above it,
-- and never the room or who is in it.
type Tile = { x: number, y: number, z: number }

local LEFT, RIGHT, TOP, BOTTOM = 2, 12, 20, 34
local function inside(x: number, y: number): boolean
    return x > LEFT and x < RIGHT and y > TOP and y < BOTTOM
end

local function stand(player: number, x: number, y: number, z: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = z } } })
    t.run_ticks(2)
end

-- Takes the helm `after` seconds into a takeoff through a room on `level`.
local function through(level: number, after: number): ()
    local caller = bench.world("b", 9, 13)
    local pilot, hermit = t.join(), t.join()
    for x = LEFT, RIGHT do
        for y = TOP, BOTTOM do
            assert(t.set_composition(x, y, if inside(x, y) then "floor" else "wall", level))
            if level < 3 then
                assert(t.set_composition(x, y, "floor", level + 1))
            else
                assert(t.set_roof_composition(x, y, "floor"))
            end
        end
    end
    stand(pilot, 7, 25, 0)
    stand(hermit, 7, 27, level)

    t.received(pilot)
    bench.use(caller, 8, 20, "berth_console")
    for _ = 1, 8 * t.tick_hz() do
        if #t.ledger_rows("region_moved") == 1 then
            break
        end
        t.run_ticks(1)
    end
    assert(#t.ledger_rows("region_moved") == 1, bench.read(caller))
    t.run_seconds(after)
    local x, y = t.pos(pilot)
    t.received(pilot)
    t.click(pilot, x - 1, y - 1, (assert(t.target_at(pilot, x - 1, y - 1, "flight_panel"))))

    local eye: Tile? = nil
    for _ = 1, 10 do
        t.run_seconds(0.5)
        for _, frame in t.received(pilot) :: any do
            local msg = if frame.kind == "Camera" then frame.value.msg else nil
            if type(msg) ~= "table" then
                continue
            end
            local at: Tile? = if msg.ViewpointCamera then msg.ViewpointCamera.at else nil
            if at then
                eye = at
                assert(at.z ~= level or not inside(at.x, at.y), `the picture is taken in the room, at {at.x},{at.y},{at.z}`)
            end
            local view = msg.View
            for _, seen in if view then view.levels else {} do
                local bounds = view.bounds
                for index = 0, bounds.width * bounds.height - 1 do
                    local tile_x, tile_y = bounds.origin.x + index % bounds.width, bounds.origin.y + index // bounds.width
                    local shown = bit32.extract(seen.bits[index // 8 + 1] or 0, index % 8) == 1
                    assert(seen.level ~= level or not shown or not inside(tile_x, tile_y), `the picture shows {tile_x},{tile_y} in the room`)
                end
            end
        end
    end
    local said = table.concat(t.messages(pilot), " ")
    assert(string.find(said, "You have the helm", 1, true), said)
    assert(eye, "there is a picture")
    bench.clean()
end

through(2, 1.7)
through(3, 2.2)
