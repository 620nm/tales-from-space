local bench = require("@helpers/shuttle_bench")

-- Nothing plugged in or linked across a ship's hull holds it past its time. It
-- comes loose at the launch, and works again once the ship is back.
-- Aft of the cabin divider so the forward cabin stays isolated from shore.
local ROW = 29
local timings = t.content_module("shuttles/timings") :: any

type Case = {
    name: string,
    cut: "cord" | "link",
    ground: string,
    cables: string,
    -- Sets the case up on the docked ship and answers whether it works now.
    connect: (caller: number) -> (() -> boolean),
}

local function cable(x: number, channel: string): string
    return string.format('(x:%d,y:%d,conduit:"power",channel:"%s",kind:"cable",facing:15),', x, ROW, channel)
end

local function spawn(kind: string, prototype: string, x: number, properties: { [string]: string }?): number
    local made: any = t.staff_edit({
        Spawn = { kind = kind, prototype = prototype, pos = { x = x, y = ROW, z = 0 }, properties = properties },
    })
    t.run_ticks(2)
    return assert(tonumber(made.entity), "the spawn names its entity")
end

-- Knock out the window between the cabin and the strip beside the pad.
local function breach(): ()
    assert(t.set_composition(3, ROW, "floor", 0, "open"))
end

local function plugged_in(machine: number): () -> boolean
    return function(): boolean
        return t.inspect(machine, "Corded") == true
    end
end

local function step(player: number, direction: "south" | "west", count: number): ()
    for _ = 1, count do
        t.move(player, direction)
        t.run_seconds(0.4)
    end
end

local CASES: { Case } = {
    {
        name = "a machine aboard on a socket ashore",
        cut = "cord",
        ground = string.format('(1,%d,"generator"),(2,%d,"utility_outlet_port"),', ROW, ROW),
        cables = cable(1, "l1") .. cable(2, "l1"),
        connect = function(): () -> boolean
            breach()
            -- Seal the divider between cabins so the forward socket and flight
            -- panel stay isolated from the aft machine and shore socket.
            for x = 6, 8 do
                assert(t.set_composition(x, 27, "wall", 0))
            end
            return plugged_in(spawn("machine", "photocopier", 5))
        end,
    },
    {
        name = "a machine ashore on a socket aboard",
        cut = "cord",
        ground = "",
        cables = "",
        connect = function(): () -> boolean
            -- An electrician walks aboard and lays one length of cable.
            local fitter = t.join()
            t.give(fitter, "cable_coil")
            local x = t.pos(fitter)
            step(fitter, "west", x - 7)
            for row = 20, ROW do
                if row == 20 or row == 21 then
                    bench.use(fitter, 7, row, if row == 20 then "airlock" else "shuttle_hatch")
                    t.run_seconds(0.75)
                end
                step(fitter, "south", 1)
            end
            step(fitter, "west", 2)
            assert(t.set_composition(4, ROW, "plating", 0, "open"))
            t.run_ticks(2)
            t.click_tile(fitter, 4, ROW)
            t.run_seconds(1.5)
            assert(#t.conduit_channels(4, ROW, "power") == 1, "the cable is down")
            t.staff_edit({ Move = { target = t.body_id(fitter), pos = { x = 6, y = 18, z = 0 } } })
            spawn("structure", "generator", 4)
            spawn("structure", "utility_outlet_port", 4)
            breach()
            return plugged_in(spawn("machine", "photocopier", 2))
        end,
    },
    {
        name = "a button aboard linked to a box ashore",
        cut = "link",
        ground = string.format('(0,%d,"generator"),(1,%d,"apn"),', ROW, ROW),
        cables = cable(0, "l2") .. cable(1, "l2") .. cable(1, "l1"),
        connect = function(): () -> boolean
            local before = #t.ledger_rows("link_accepted")
            spawn("structure", "airlock_button", 4, { mount = "west" })
            -- The box says who joined it. A cut leaves no release of its own.
            return function(): boolean
                local joined = #t.ledger_rows("link_accepted") - before
                return joined == #t.ledger_rows("region_connections_cut") + 1
            end
        end,
    },
}

-- Call the ship from the hall and count the ticks until it has moved.
local function launch(caller: number, moves: number): number
    bench.use(caller, 8, 20, "berth_console")
    local waited = 0
    while #t.ledger_rows("region_moved") < moves and waited < 20 * t.tick_hz() do
        t.run_ticks(1)
        waited += 1
    end
    return waited
end

-- One person at each end of the cut, and one upstairs who sees neither.
local function witnesses(): { [string]: number }
    local spots: { [string]: { x: number, y: number, z: number } } = {
        ashore = { x = 0, y = ROW, z = 0 },
        aboard = { x = 6, y = ROW, z = 0 },
        upstairs = { x = 8, y = 4, z = 2 },
    }
    local people: { [string]: number } = {}
    for where, pos in spots do
        people[where] = t.join()
        t.staff_edit({ Move = { target = t.body_id(people[where]), pos = pos } })
    end
    return people
end

local function read(player: number, line: string): number
    local count = 0
    for _, message in t.messages(player) do
        if message == line then
            count += 1
        end
    end
    return count
end

local on_time = launch(bench.world("b", 9, 13), 1)
bench.clean()
-- `bench.use` has run two ticks before the count starts.
assert(on_time + 2 >= timings.IGNITION_SECONDS * t.tick_hz(), "the engines get their time")

for _, case in CASES do
    local caller = bench.world("b", 9, 13, { shore = ROW, ground = case.ground, cables = case.cables })
    local works = case.connect(caller)
    t.run_seconds(4)
    assert(works(), case.name .. ": works at the berth")

    local people: { [string]: number } = if case == CASES[1] then witnesses() else {}
    local late = launch(caller, 1) - on_time
    bench.clean()
    t.run_seconds(1)
    for where, player in people do
        local lines = read(player, "A plug is yanked loose!")
        assert(lines == (if where == "upstairs" then 0 else 1), string.format("%s: %d lines", where, lines))
    end
    assert(late == 0, string.format("%s: the ship leaves %d ticks late", case.name, late))
    local rows = t.ledger_rows("region_connections_cut") :: any
    assert(#rows == 1 and #rows[1].cut == 1, case.name .. ": one row names one cut")
    assert(rows[1].cut[1].kind == case.cut, case.name .. ": " .. tostring(rows[1].cut[1].kind))
    t.run_seconds(3)
    assert(not works(), case.name .. ": is loose in the air")

    -- Up to the terminal, and back once the console there has let it go.
    t.run_seconds(bench.FLIGHT_SECONDS + 3)
    assert(#t.ledger_rows("region_moved") == 2, case.name .. ": " .. bench.read(caller))
    launch(caller, 3)
    t.run_seconds(bench.FLIGHT_SECONDS + 5)
    bench.clean()
    assert(#t.ledger_rows("region_moved") == 4, case.name .. ": " .. bench.read(caller))
    assert(works(), case.name .. ": works again at the berth")
    assert(#t.script_errors() == 0)
end
