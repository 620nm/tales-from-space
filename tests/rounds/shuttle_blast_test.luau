-- The liner's takeoff from pad B of the shuttle yard: snow flies off every open
-- side, and the engines move only whoever stands within two tiles of the hull.
-- The hull covers x 23..35 and y 31..39, its bow west against the pier.
t.world_file("shuttle_yard.ron", 0, "free_build")
local pilot = t.join()
local TILES_OFF = { 1, 2, 3, 5 }
local COLUMN, SIDE = 29, 39
local bystanders: { number } = {}
for index in TILES_OFF do
    bystanders[index] = t.join()
end
t.run_seconds(1)

local function place(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 0 } } })
end
place(pilot, 21, 34)
t.run_ticks(2)
t.click(pilot, 22, 34, assert(t.target_at(pilot, 22, 34, "berth_console")))
t.run_seconds(4.5)
for index, tiles in TILES_OFF do
    place(bystanders[index], COLUMN + index % 2, SIDE + tiles)
end

local function departures(): number
    local count = 0
    for _, row in t.ledger_rows("region_moved") do
        count += if row.placement == "departures" then 1 else 0
    end
    return count
end
for _ = 1, 3 * t.tick_hz() do
    if departures() == 1 then
        break
    end
    t.run_ticks(1)
end
assert(departures() == 1, "the liner is away")
for index, tiles in TILES_OFF do
    local _, y = t.pos(bystanders[index])
    assert(y == SIDE + tiles, `nobody has moved before the launch: {tiles} tiles off stands at {y}`)
end

local north_kg, south_kg, east_kg, flakes = 0, 0, 0, 0
for _ = 1, 6 do
    t.run_seconds(0.5)
    local kg, _, north = t.loft(COLUMN, 30)
    north_kg += if north > 0 then kg else 0
    local drawn
    kg, _, north, drawn = t.loft(COLUMN, SIDE + 1)
    flakes += drawn
    south_kg += if north < 0 then kg else 0
    local stern, east = t.loft(36, 35)
    east_kg += if east > 0 then stern else 0
end
assert(north_kg > 0 and south_kg > 0 and east_kg > 0, `outward snow: {north_kg}, {south_kg}, {east_kg} kg/m2`)
assert(flakes > 0, "and whoever stands there is shown it")

t.run_seconds(3)
for index, tiles in TILES_OFF do
    local _, y = t.pos(bystanders[index])
    if tiles <= 2 then
        assert(y > SIDE + 2, `{tiles} tiles off is blown clear, not left at {y}`)
    else
        assert(y == SIDE + tiles, `{tiles} tiles off stays put, not at {y}`)
    end
end
