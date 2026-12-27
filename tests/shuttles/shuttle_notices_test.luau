local eva = require("@helpers/eva")
local bench = require("@helpers/shuttle_bench")

-- What people around a berth are told and shown before a landing.
local timings = t.content_module("shuttles/timings") :: any

local function warned(): { SpecLedgerRow }
    return t.ledger_rows("lunatic/tfs:landing_warned")
end

local function said(player: number, words: string): boolean
    for _, line in t.messages(player) do
        if string.find(line, words, 1, true) then
            return true
        end
    end
    return false
end

-- The outlines a viewer was sent, the seconds each text beside them gave, and
-- whether the last one has been taken away.
local function markings(player: number): (number, { number }, boolean)
    local outlines, left, ended = 0, {}, false
    for _, frame in t.received(player) do
        if (frame :: any).kind == "VisualEmitEvent" then
            local event = (frame :: any).value
            local text = event.layers[1].Text
            if text and text.duration_ms == 0 then
                ended = true
            elseif text then
                assert(event.texts[1].words == "DANGER\n\u{FFFC}s", event.texts[1].words)
                assert(text.countdown.step_ms == 100 and text.countdown.decimals == 1)
                assert(text.overhead, "the ship does not hide it")
                left[#left + 1] = text.countdown.left_ms / 1000
                ended = false
            else
                outlines += 1
            end
        end
    end
    return outlines, left, ended
end

local function full_warning(landing: SpecLedgerRow, warning: SpecLedgerRow): boolean
    return landing.tick - warning.tick == timings.LANDING_WARNING_SECONDS * t.tick_hz()
end

-- The shuttle clips a listener heard, in order.
local function clips(player: number): string
    local heard: { string } = {}
    for _, name in t.sounds(player) do
        if string.find(name, "shuttle_", 1, true) then
            heard[#heard + 1] = name
        end
    end
    return table.concat(heard, " ")
end

-- Called to the far terminal, the ship is announced there and not here.
-- Fifteen tiles away it is heard as well, muffled. Nobody hears both.
local player = bench.world("b", 9, 13)
local distant = t.join()
t.staff_edit({ Move = { target = t.body_id(distant), pos = { x = 8, y = 5, z = 0 } } })
t.run_ticks(2)
bench.use(player, 8, 20, "berth_console")
t.sounds(distant)
t.run_seconds(7)
local departure, muffled = clips(player), clips(distant)
assert(departure == "shuttle_begin shuttle_launch", departure)
assert(muffled == "shuttle_begin_far shuttle_launch_far", muffled)
t.run_seconds(15)
bench.clean()
local out = t.ledger_rows("region_moved")
assert(#out == 2 and #warned() == 1 and full_warning(out[2], warned()[1]), bench.read(player))
assert(not said(player, "final approach"))

-- Called back, it is announced here, with its outline until touchdown.
bench.use(player, 8, 20, "berth_console")
t.received(player)
local back = t.ledger_rows("region_moved")
for _ = 1, 22 * t.tick_hz() do
    if #back == 4 then
        break
    end
    t.run_ticks(1)
    back = t.ledger_rows("region_moved")
end
-- Read in the very tick in which the ship's tiles come.
local outlines, left, ended = markings(player)
assert(ended, "the time goes with the landing, not after it")
t.run_seconds(2)
bench.clean()
assert(#back == 4 and #warned() == 2 and full_warning(back[4], warned()[2]), bench.read(player))
assert(said(player, "Landing in 10 s."), "the notice says how long is left")
local heard = t.sounds(player)
assert(not table.find(heard, "twobeep_high"), "the pad does not beep")
assert(table.find(heard, "shuttle_arrive") and not table.find(heard, "shuttle_arrive_far"), "the ship is heard arriving")
assert(outlines == timings.LANDING_WARNING_SECONDS // timings.MARKING_PULSE_SECONDS)
assert(#left == outlines, "the countdown stands wherever the outline does")
for index, seconds in left do
    local due = timings.LANDING_WARNING_SECONDS - (index - 1) * timings.MARKING_PULSE_SECONDS
    assert(math.abs(seconds - due) <= 1 / t.tick_hz(), `{seconds} s shown with {due} s to go`)
end
t.run_seconds(5)
outlines, left = markings(player)
assert(outlines == 0 and #left == 0, "the outline goes once the ship is down")

-- Without the access nobody can send a ship, but the schedule still runs.
local visitor = bench.world("b", 9, 13)
t.unequip(visitor, "id")
t.run_ticks(2)
t.drop(visitor)
t.run_ticks(2)
bench.use(visitor, 8, 20, "berth_console")
t.run_seconds(8)
bench.clean()
assert(said(visitor, "Access denied. Flight controls need"))
assert(#t.ledger_rows("region_moved") == 0, bench.read(visitor))

-- The first scheduled ship tells whoever stands under it, floor or no floor.
local stander = bench.world("a", 7, 11, { outdoors = true })
eva.suit_up({ stander })
for x = 3, 5 do
    if x > 3 then
        assert(t.set_composition(x, 23, "floor", 0, "open"))
    end
    t.move(stander, "east")
    t.run_seconds(0.5)
end
t.run_seconds(14)
local notice = warned()[1] :: any
assert(#warned() == 1 and notice.fields.on_pad == "1", "one body stands on the pad")
assert(said(stander, "Get off the pad"))

-- Whoever is on something built one level up gets the warning too: the roof comes
-- down there. Someone beside the outline does not.
local aloft = bench.world("a", 7, 11, { outdoors = true })
local beside = t.join()
eva.suit_up({ aloft, beside })
for x, who in { [7] = aloft, [2] = beside } do
    assert(t.set_composition(x, 26, "floor", 1))
    t.staff_edit({ Move = { target = t.body_id(who), pos = { x = x, y = 26, z = 1 } } })
end
t.run_seconds(16)
assert(#warned() == 1 and (warned()[1] :: any).fields.on_pad == "1")
assert(said(aloft, "Get off the pad") and not said(beside, "Get off the pad"))
