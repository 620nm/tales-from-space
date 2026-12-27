-- Two ships over one spot, then side by side with one tile between them, and both
-- away in the same tick.
local eva = require("@helpers/eva")
local pair = require("@helpers/shuttle_pair")
local ui_controls = require("@helpers/ui_controls")
local timings = t.content_module("shuttles/timings") :: any
local LAND_SECONDS = timings.LANDING_SECONDS + 4
local GAP, ROW = 16, 50
-- The liner points south, its hatch in the bow.
local HATCH_X, HATCH_Y = 11, 56

-- One over the other, both pilots order the landing. The second to come down
-- finds a ship there, and climbs back up.
local caller, pilots = pair.aloft()
pair.fly_to(pilots.b, "b", pair.LINER)
ui_controls.press(pilots.b, "/act/descend")
t.run_seconds(4)
ui_controls.press(pilots.b, "/act/stop")
t.run_seconds(2)
pair.fly_to(pilots.a, "a", { x = 11, y = 48 })
assert(pair.at("a").height - pair.at("b").height > 2, "the courier is over the liner")
local flown = #pair.moves("a")
pair.land(pilots.b)
pair.land(pilots.a)
pair.heard(pilots.a, "The ship sets down here")
t.run_seconds(LAND_SECONDS)
assert(#pair.moves("a") == flown and pair.moves("b")[#pair.moves("b")].target_tile, "one ship is down")
pair.heard(pilots.a, "Another ship is in the way")
t.run_seconds(8)
t.messages(pilots.a)
pair.land(pilots.a)
pair.heard(pilots.a, "nother ship")
t.run_seconds(LAND_SECONDS)
assert(#pair.moves("a") == flown, "nor is it let down on a ship that lies there")
assert(#pair.rows("lunatic/tfs:crushed") == 0)

-- Beside it there is room, also for somebody in between, and while somebody
-- boards the liner by its hatch.
local between, aboard, boarder = t.join(), t.join(), t.join()
eva.suit_up({ between, aboard, boarder })
pair.stand(between, GAP, 52)
pair.stand(aboard, 11, 49)
pair.fly_to(pilots.a, "a", { x = pair.COURIER.x + 1, y = pair.COURIER.y })
pair.land(pilots.a)
pair.stand(boarder, HATCH_X, HATCH_Y + 1)
for _ = 1, LAND_SECONDS * t.tick_hz() do
    -- From a second before the touchdown the boarder walks north through the hatch.
    local warned = pair.rows("lunatic/tfs:landing_warned")
    local since = t.now() - warned[#warned].tick
    if since >= (timings.LANDING_WARNING_SECONDS - 1) * t.tick_hz() and since % 5 == 0 then
        t.move(boarder, "north")
    end
    t.run_ticks(1)
end
assert(#pair.moves("a") == flown + 1, "the courier is down")
assert(select(2, t.pos(boarder)) < HATCH_Y and assert(t.body(boarder)).animate, "the boarder is aboard the liner")
local x, y = t.pos(between)
assert(x == GAP and y == 52 and assert(t.body(between)).animate, `untouched, not at {x},{y}`)

-- A pipe and a cable run from cabin to cabin.
for column = GAP - 1, GAP + 1 do
    assert(t.set_composition(column, ROW, "plating", 0, "open"))
end
-- The inrush through the hulls would drag a fitter along.
t.run_seconds(20)
for _, kind in { "cable_coil", "pipe" } do
    local fitter = t.join()
    eva.suit_up({ fitter })
    for column = GAP - 1, GAP + 1 do
        pair.stand(fitter, column - 1, ROW)
        if not t.hands(fitter).held then
            t.give(fitter, kind)
        end
        t.click_tile(fitter, column, ROW)
        t.run_seconds(1.5)
    end
    pair.stand(fitter, 25, 41)
end
for column = GAP - 1, GAP + 1 do
    assert(t.conduit_instance(column, ROW, "pipe", "l3", 0), `a pipe on {column}`)
    assert(#t.conduit_channels(column, ROW, "power") > 0, `a cable on {column}`)
end

-- Both consoles are used in one tick. The suited observer stays in the gap.
local other = t.join()
local before_x, before_y = t.pos(between)
assert(before_x == GAP and before_y == 52 and assert(t.body(between)).controllable, "still fit to work in the gap")
pair.stand(caller, 11, 28)
pair.stand(other, 29, 45)
local called = t.now()
t.click(caller, 11, 29, assert(t.target_at(caller, 11, 29, "berth_console")))
t.click(other, 29, 44, assert(t.target_at(other, 29, 44, "berth_console")))
t.run_seconds(timings.IGNITION_SECONDS + 0.5)
local first, second = pair.moves("a")[flown + 2], pair.moves("b")[#pair.moves("b")]
assert(first and second.target_site == "flight" and first.tick == second.tick, "both leave in one tick")
assert(first.tick - called <= (timings.IGNITION_SECONDS + 0.1) * t.tick_hz(), `after {first.tick - called} ticks`)
local parted: { [string]: number } = {}
for _, row in pair.rows("region_connections_cut") do
    for _, cut in row.cut do
        parted[cut.kind] = (parted[cut.kind] or 0) + 1
    end
end
assert(parted.pipe == 2, `the pipe parts at both hulls, not {parted.pipe}`)
assert(t.conduit_instance(GAP, ROW, "pipe", "l3", 0), "the length in between stays")

-- Everybody is where they belong, and both ships land at home.
t.run_seconds(timings.TAKEOFF_SECONDS)
assert(assert(t.body(between)).animate and select(2, t.pos(between)) > 40, "whoever stood between is still there")
for _, player in { aboard, boarder } do
    assert(assert(t.body(player)).animate and select(2, t.pos(player)) < 30, "whoever was aboard has left")
end
t.run_seconds(LAND_SECONDS)
for _, letter in { "a", "b" } :: { pair.Letter } do
    local moves = pair.moves(letter)
    assert(moves[#moves].target_site == "apron_" .. letter, tostring(moves[#moves].target_site))
end
assert(#pair.rows("lunatic/tfs:crushed") == 0 and #pair.rows("lunatic/tfs:overboard") == 0)
pair.clean()
