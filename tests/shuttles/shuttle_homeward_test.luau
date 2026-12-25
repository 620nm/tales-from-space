local bench = require("@helpers/shuttle_bench")
local ui_controls = require("@helpers/ui_controls")
local timings = t.content_module("shuttles/timings") :: any

-- A pilot lets go of the liner somewhere over the yard, and it flies home from
-- there: no jump, and the ground is warned for as long as ever.
type Way = "north" | "south" | "east" | "west"
type Case = { name: string, way: Way?, seconds: number, height: "climb" | "descend" }

local function rows(event: string): { any }
    return t.ledger_rows(event) :: any
end

local function moves(): { any }
    local out: { any } = {}
    for _, row in rows("region_moved") do
        if row.placement == "departures" then
            out[#out + 1] = row
        end
    end
    return out
end

-- Pad B points south, so the cabin's south is the way to the hall.
local CASES: { Case } = {
    { name = "right beside the pad", way = "east", seconds = 0.3, height = "descend" },
    { name = "over the hall", way = "south", seconds = 2, height = "climb" },
    { name = "at the far end of the map", way = "north", seconds = 5, height = "climb" },
}
for _, case in CASES do
    t.world_file("shuttle_yard.ron", 0, "free_build")
    local caller, pilot = t.join(), t.join()
    t.run_seconds(1)
    t.staff_edit({ Move = { target = t.body_id(pilot), pos = { x = 30, y = 39, z = 0 } } })
    t.staff_edit({ Move = { target = t.body_id(caller), pos = { x = 29, y = 45, z = 0 } } })
    t.run_ticks(2)
    bench.use(caller, 29, 44, "berth_console")
    for _ = 1, 10 * t.tick_hz() do
        if #moves() == 1 then
            break
        end
        t.run_ticks(1)
    end
    t.run_seconds(1)
    local x, y = t.pos(pilot)
    t.click(pilot, x - 1, y - 1, (assert(t.target_at(pilot, x - 1, y - 1, "flight_panel"))))
    local taken = t.now()
    t.run_seconds(1)
    ui_controls.press(pilot, "/act/" .. case.height)
    t.run_seconds(4)
    t.hold_direction(pilot, case.way)
    t.run_seconds(case.seconds)
    t.hold_direction(pilot)
    ui_controls.press(pilot, "/act/release")
    t.run_seconds(4)
    bench.smooth(moves()[1].arrival.instance, taken)
    for _ = 1, 60 * t.tick_hz() do
        if #moves() == 2 then
            break
        end
        t.run_ticks(1)
    end
    assert(#moves() == 2 and moves()[2].target_site == "terminal_b", case.name .. ": it comes home")
    bench.smooth(moves()[1].arrival.instance, taken)
    bench.clean()
    local warned: any = nil
    for _, row in rows("lunatic/tfs:landing_warned") do
        if row.fields.placement == "departures" then
            assert(not warned, case.name .. ": one warning")
            warned = row
        end
    end
    local notice = (moves()[2].tick - assert(warned).tick) / t.tick_hz()
    assert(math.abs(notice - timings.LANDING_WARNING_SECONDS) < 0.11, `{case.name}: {notice} s of warning`)
end
