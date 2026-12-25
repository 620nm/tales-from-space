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

local function outlines(player: number): number
    local seen = 0
    for _, frame in t.received(player) do
        if (frame :: any).kind == "VisualEmitEvent" then
            seen += 1
        end
    end
    return seen
end

local function full_warning(landing: SpecLedgerRow, warning: SpecLedgerRow): boolean
    return landing.tick - warning.tick == timings.LANDING_WARNING_SECONDS * t.tick_hz()
end

-- The shuttle clips a listener heard, in order, without their distant copies.
local function clips(player: number): string
    local heard: { string } = {}
    for _, name in t.sounds(player) do
        if string.find(name, "shuttle_", 1, true) and not string.find(name, "_far", 1, true) then
            heard[#heard + 1] = name
        end
    end
    return table.concat(heard, " ")
end

-- Called to the far terminal, the ship is announced there and not here.
local player = bench.world("b", 9, 13)
bench.use(player, 8, 20, "berth_console")
t.run_seconds(7)
local departure = clips(player)
assert(departure == "shuttle_begin shuttle_launch", departure)
t.run_seconds(15)
bench.clean()
local out = t.ledger_rows("region_moved")
assert(#out == 2 and #warned() == 1 and full_warning(out[2], warned()[1]), bench.read(player))
assert(not said(player, "final approach"))

-- Called back, it is announced here, with its outline and tone until touchdown.
bench.use(player, 8, 20, "berth_console")
t.received(player)
t.run_seconds(22)
bench.clean()
local back = t.ledger_rows("region_moved")
assert(#back == 4 and #warned() == 2 and full_warning(back[4], warned()[2]), bench.read(player))
assert(said(player, "Landing in 10 s."), "the notice says how long is left")
local heard = t.sounds(player)
assert(table.find(heard, "twobeep_high"), "the pad sounds its tone")
assert(table.find(heard, "shuttle_arrive") and table.find(heard, "shuttle_arrive_far"), "the ship is heard arriving")
assert(outlines(player) == timings.LANDING_WARNING_SECONDS // timings.MARKING_PULSE_SECONDS)
t.run_seconds(5)
assert(outlines(player) == 0, "the outline goes once the ship is down")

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
for x, who in { [7] = aloft, [2] = beside } do
    assert(t.set_composition(x, 26, "floor", 1))
    t.staff_edit({ Move = { target = t.body_id(who), pos = { x = x, y = 26, z = 1 } } })
end
t.run_seconds(16)
assert(#warned() == 1 and (warned()[1] :: any).fields.on_pad == "1")
assert(said(aloft, "Get off the pad") and not said(beside, "Get off the pad"))
