local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local timings = t.content_module("shuttles/timings") :: any

-- Once people are warned the ship comes down on its tick and kills, whatever is
-- broken of what steers it, calls it, speaks for it or keeps its trip.
type Loss = "console" | "panel" | "beacon" | "pilot"

local function lose(loss: Loss, caller: number, pilot: number, panel: any): ()
    if loss == "console" then
        assert(t.destroy(assert(t.target_at(caller, 8, 20, "berth_console"))) == nil)
    elseif loss == "panel" then
        assert(t.destroy(panel) == nil)
    elseif loss == "beacon" then
        local all = spot.rows("body_spawned")
        assert(t.destroy(all[#all].target) == nil)
    else
        t.disconnect(pilot)
    end
end

local function panel_of(pilot: number): any
    local x, y = t.pos(pilot)
    local panel = t.target_at(pilot, x - 1, y - 1, "flight_panel")
    assert(panel, "the panel is at hand")
    return panel
end

local function hit(name: string, down: any, warned: any, site: string): ()
    assert(down.tick - warned.tick == timings.LANDING_WARNING_SECONDS * t.tick_hz(), `{name}: {down.tick - warned.tick} ticks after the warning`)
    t.run_ticks(4)
    local dead = spot.rows("lunatic/tfs:crushed")
    assert(#dead == 1, `{name}: {#dead} dead`)
    assert(dead[1].fields.site == site and dead[1].fields.placement == "departures", name)
    assert(#t.script_errors() == 0, name)
    bench.smooth()
end

local cases: { { Loss } } = {
    { "console" },
    { "panel" },
    { "beacon" },
    { "pilot" },
    { "console", "panel", "beacon", "pilot" },
}
for _, losses in cases do
    local name = table.concat(losses, " and ")
    local caller, pilot = spot.aloft()
    local victim = t.join()
    bench.stand(victim, spot.UNDER_X, spot.UNDER_Y)
    -- Furniture makes way here, too.
    bench.aboard("structure", "locker", 8, 40)
    local panel = panel_of(pilot)
    spot.land(pilot)
    local warned = spot.until_rows("lunatic/tfs:landing_warned", 1, 5)
    t.run_seconds(2)
    for _, loss in losses do
        lose(loss, caller, pilot, panel)
    end
    local down = spot.until_rows("region_moved", 2, 12)
    assert(down.target_tile, name .. ": at the spot")
    hit(name, down, warned, "spot_b")
    t.run_seconds(2)
    assert(not assert(t.door_at(down.target_tile.x, down.target_tile.y)).latches.bolted, name .. ": whoever is aboard can leave")
    t.run_seconds(8)
    assert(#spot.rows("region_moved") == 2, name .. ": and there it stays")
end

-- The same at a berth, for a ship nobody steers.
for _, losses in { { "console" }, { "panel" }, { "console", "panel" } } :: { { Loss } } do
    local name = "a berth without " .. table.concat(losses, " and ")
    local caller = bench.world("b", 9, 13)
    local rider = t.join()
    bench.stand(rider, 7, 25)
    bench.use(caller, 8, 20, "berth_console")
    spot.until_rows("region_moved", 2, 40)
    t.run_seconds(3)
    bench.use(caller, 8, 20, "berth_console")
    local before = #spot.rows("lunatic/tfs:landing_warned")
    spot.until_rows("region_moved", 3, 10)
    t.run_seconds(1)
    local panel = panel_of(rider)
    local victim = t.join()
    bench.stand(victim, 7, 27)
    local warned = spot.until_rows("lunatic/tfs:landing_warned", before + 1, 12)
    t.run_seconds(2)
    for _, loss in losses do
        lose(loss, caller, rider, panel)
    end
    local home = spot.until_rows("region_moved", 4, 12)
    assert(home.target_site == "apron_b", tostring(home.target_site))
    hit(name, home, warned, "apron_b")
    t.run_seconds(3)
    assert(not assert(t.door_at(7, 21)).latches.bolted, name .. ": whoever is aboard can leave")
end

-- With everything gone and a wall across the spot, the ship goes to its berth. It
-- pushes people aside there: nobody has warned them.
local witness, last = spot.aloft()
local panel = panel_of(last)
spot.land(last)
spot.until_rows("lunatic/tfs:landing_warned", 1, 5)
for _, loss in { "console", "panel", "beacon", "pilot" } :: { Loss } do
    lose(loss, witness, last, panel)
end
assert(t.set_composition(5, 42, "wall", 0))
local away = spot.until_rows("region_moved", 2, 20)
assert(away.target_site == "terminal_b", tostring(away.target_site))
assert(#spot.rows("lunatic/tfs:crushed") == 0 and #t.script_errors() == 0)
