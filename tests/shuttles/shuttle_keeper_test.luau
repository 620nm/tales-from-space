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

-- Lost before the ten seconds or in them, the console takes nothing away either.
-- People are warned in full: as many outlines, counts and tones as with it, and a
-- blast. The ship comes on the same tick as ever.
type Warned = { outlines: number, counts: number, tones: number, blasts: number, air: number }
local whole: Warned? = nil
for _, lost in { "never", "before", "during" } do
    local caller = bench.world("b", 9, 13)
    bench.use(caller, 8, 20, "berth_console")
    spot.until_rows("region_moved", 2, 40)
    t.run_seconds(3)
    bench.use(caller, 8, 20, "berth_console")
    local before = #spot.rows("lunatic/tfs:landing_warned")
    local up = spot.until_rows("region_moved", 3, 10)
    local victim = t.join()
    bench.stand(victim, 7, 27)
    t.messages(victim)
    t.run_seconds(1)
    if lost == "before" then
        lose("console", caller, 0, nil)
    end
    t.received(victim)
    local warned = spot.until_rows("lunatic/tfs:landing_warned", before + 1, 12)
    t.sounds(victim)
    local blown = #spot.rows("wind_source_started")
    assert(tonumber(warned.fields.on_pad) == 1, `{warned.fields.on_pad} on the pad`)
    t.run_ticks(4)
    local said = table.concat(t.messages(victim), " ")
    assert(string.find(said, "right on top of you", 1, true), said)
    -- A lost console's part is called from the pad itself.
    assert(lost ~= "before" or string.find(said, "Berth B", 1, true), said)
    if lost == "during" then
        t.run_seconds(1)
        lose("console", caller, 0, nil)
    end
    local home = spot.until_rows("region_moved", 4, 14)
    local got: Warned = {
        outlines = 0,
        counts = 0,
        tones = 0,
        blasts = #spot.rows("wind_source_started") - blown,
        air = home.tick - up.tick,
    }
    for _, frame in t.received(victim) :: any do
        if frame.kind == "VisualEmitEvent" then
            local text = frame.value.layers[1].Text
            if not text then
                got.outlines += 1
            elseif text.duration_ms > 0 then
                got.counts += 1
            end
        end
    end
    for _, name in t.sounds(victim) do
        got.tones += if name == "twobeep_high" then 1 else 0
    end
    hit(lost, home, warned, "apron_b")
    -- A blast that never began cannot be stopped, and that is all that is refused.
    for _, row in t.ledger_rows("script_effect_refused") :: any do
        assert(row.effect == "wind.stop", `{row.effect}: {row.why}`)
    end
    local all = whole or got
    whole = all
    assert(got.air == all.air, `{lost}: {got.air} ticks in the air, not {all.air}`)
    assert(got.outlines >= all.outlines and got.counts >= all.counts, `{lost}: {got.outlines} outlines, {got.counts} counts`)
    assert(got.tones >= all.tones - 1 and got.blasts == all.blasts, `{lost}: {got.tones} tones, {got.blasts} blasts`)
end

-- A ship that lies in the open without its console is no wreck: its panel sends it
-- home, with doors, warning and all.
for _, when in { "at rest", "on its way down", "as it comes to rest" } do
    local caller, pilot = spot.aloft()
    spot.land(pilot)
    if when == "as it comes to rest" then
        -- Its flight map is given up then, and no new one is asked for yet.
        spot.until_rows("region_moved", 2, 16)
    else
        t.run_seconds(if when == "at rest" then 18 else 6)
    end
    lose("console", caller, pilot, nil)
    t.run_seconds(16)
    assert(#spot.rows("region_moved") == 2, when .. ": it is down")
    t.messages(pilot)
    local x, y = t.pos(pilot)
    local panel = panel_of(pilot)
    local told = table.concat(assert(t.examine(pilot, x - 1, y - 1, panel)).lines, " ")
    assert(string.find(told, "can still send the ship home", 1, true), told)
    t.click(pilot, x - 1, y - 1, panel)
    t.run_ticks(2)
    local answer = table.concat(t.messages(pilot), " ")
    assert(string.find(answer, "flies home by its own panel", 1, true) and string.find(answer, "The ship leaves in 5 s", 1, true), answer)
    local lies = spot.rows("region_moved")[2].target_tile
    t.run_seconds(timings.IGNITION_SECONDS - 0.4)
    assert(assert(t.door_at(lies.x, lies.y)).latches.bolted, when .. ": the hatch is bolted for the launch")
    local before = #spot.rows("lunatic/tfs:landing_warned")
    spot.until_rows("region_moved", 3, 10)
    local waiter = t.join()
    t.staff_edit({ Move = { target = t.body_id(waiter), pos = { x = 7, y = 12, z = 2 } } })
    local warned = spot.until_rows("lunatic/tfs:landing_warned", before + 1, 10)
    t.run_ticks(2)
    spot.heard(pilot, "The ship lands in 10 s")
    local home = spot.until_rows("region_moved", 4, 14)
    assert(home.target_site == "terminal_b", tostring(home.target_site))
    hit(when, home, warned, "terminal_b")
    t.run_seconds(4)
    x, y = t.pos(pilot)
    t.click(pilot, x - 1, y - 1, panel)
    t.run_seconds(12)
    assert(#spot.rows("region_moved") == 4, when .. ": at its berth it stays")
end

-- One answer tells the keeper that its ship is down, or up on its way home. When
-- an error in a script loses it, the keeper looks where the ship is and goes on.
local function answer_lost(): ()
    t.fail_next_handler("maps.move_region.done")
end
local function one_error(what: string): ()
    local errors = t.script_errors()
    assert(#errors == 1 and string.find(errors[1].why, "failed by the spec", 1, true), `{what}: {#errors} errors`)
end

local deaf = bench.world("b", 9, 13)
t.run_seconds(1)
bench.use(deaf, 8, 20, "berth_console")
spot.until_rows("region_moved", 2, 40)
t.run_seconds(3)
bench.use(deaf, 8, 20, "berth_console")
spot.until_rows("region_moved", 3, 10)
t.run_seconds(3)
lose("console", deaf, deaf, nil)
answer_lost()
spot.until_rows("region_moved", 4, 16)
t.run_seconds(timings.RETRY_SECONDS + 3)
one_error("the landing")
for _, y in { 20, 21 } do
    assert(not assert(t.door_at(7, y)).latches.bolted, `the people come out by the door at {y}`)
end

local watcher, sender = spot.aloft()
spot.land(sender)
t.run_seconds(18)
lose("console", watcher, sender, nil)
local at_x, at_y = t.pos(sender)
t.click(sender, at_x - 1, at_y - 1, panel_of(sender))
answer_lost()
spot.until_rows("region_moved", 3, 10)
local returned = spot.until_rows("region_moved", 4, 40)
one_error("the launch")
assert(returned.target_site == "terminal_b", tostring(returned.target_site))

-- With everything gone and a wall across the spot, the ship goes to its berth, and
-- people are warned there, too.
local witness, last = spot.aloft()
local panel = panel_of(last)
spot.land(last)
spot.until_rows("lunatic/tfs:landing_warned", 1, 5)
for _, loss in { "console", "panel", "beacon", "pilot" } :: { Loss } do
    lose(loss, witness, last, panel)
end
assert(t.set_composition(5, 42, "wall", 0))
local waiter = t.join()
t.staff_edit({ Move = { target = t.body_id(waiter), pos = { x = 7, y = 12, z = 2 } } })
local away = spot.until_rows("region_moved", 2, 30)
assert(away.target_site == "terminal_b", tostring(away.target_site))
local warnings = spot.rows("lunatic/tfs:landing_warned")
assert(#warnings == 2 and warnings[2].fields.site == "terminal_b")
assert(away.tick - warnings[2].tick == timings.LANDING_WARNING_SECONDS * t.tick_hz())
t.run_ticks(4)
local dead = spot.rows("lunatic/tfs:crushed")
assert(#dead == 1 and dead[1].fields.site == "terminal_b", `{#dead} dead at the berth`)
assert(#t.script_errors() == 0)
