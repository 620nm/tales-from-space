local clock = require("@helpers/clock")
local conduit_matter = require("@helpers/conduit_matter")
local conduit_channels = require("@helpers/conduit_channels")
local vessel = require("@helpers/vessel")

-- Building a vent, which until now was the one machine in the
-- atmospherics kit nobody could build.
--
-- vents_test.luau is about the ARITHMETIC: what a vent does to a room
-- once it is bolted down. This file is about everything before that.
-- Both vents are ordinary content structures now -- a fitting you carry,
-- a wrench you turn, a row on the RPD's shelf and on the pipe
-- dispenser's -- so the interesting claim is that a vent an engineer
-- built is the SAME MACHINE a mapper draws, right down to bringing its
-- room back to one atmosphere.
--
-- The refusals matter as much as the successes, and they are the
-- scrubber's own (room_devices_test.luau, rpd_test.luau): a unary
-- component IS the length on its tile, so it neither needs nor permits
-- raw pipe under its center, and it reaches the run beside it through
-- one mouth.

local ui_controls = require("@helpers/ui_controls")

local ONE_ATM = 101.325
-- The release line the powered vent works to (vents.rs SUPPLY_BELOW).
local SUPPLIES_UNDER = ONE_ATM * 0.99
-- tg's five piping layers as a bitmask; 4 is layer 3, the distro run.

local function said(p: number, line: string)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

-- 0.4 s of tg's `atmos_build_speed` (RPD.dm:53), plus slack for the
-- tick the effect lands on.
local function work()
    t.run_ticks(clock.deadline_ticks(0.4) + 4)
end

-- One step, plus the move cooldown, so two calls are two steps.
local function walk(p, dir)
    t.move(p, dir)
    t.run_ticks(5)
end

-- The RPD's fitting dial, and the button on it wearing a word. Looked
-- up rather than counted, exactly as rpd_test.luau does: the shelf
-- grows, and this spec is what growing it is for.
local RECIPE = "recipe"

local function pick(p: number, label: string): string
    local data = ui_controls.record(ui_controls.state(p).data)
    for _, dial in ipairs(ui_controls.rows(data.dials)) do
        if dial.key == RECIPE then
            for _, opt in ipairs(ui_controls.rows(dial.options)) do
                if opt.label == label then
                    return ui_controls.text(opt.value)
                end
            end
        end
    end
    error("no fitting button labeled " .. label)
end

local function arm(p, label)
    ui_controls.press(p, "/dial/" .. RECIPE .. "/" .. pick(p, label))
    t.tick()
end

-- Everything standing in the run under a tile, in moles.
local function pipe_moles(x: number, y: number)
    local n = 0.0
    for _, amount in pairs(conduit_matter.gas(x, y) or {}) do
        n = n + amount
    end
    return n
end

-- ---------------------------------------------------------------
-- ONE CLICK OF THE RPD, AND THE ROOM BREATHES AGAIN.
--
-- A sealed bay with a full canister on a socket at one end and a
-- distribution main running west under the deck. There is no vent on
-- the map at all, so the line is charged and the room it runs under
-- has no way to reach it -- which is exactly the station an
-- atmospherics technician is sent to fix.
--
-- The proof is the whole chain in one go: arm the dial, click the deck,
-- and then tear the hull open, weld it shut, and watch the machine that
-- was conjured out of a hand tool bring its own tile back to one
-- atmosphere out of the bottle and nowhere else.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "vent bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'c': (composition: (components: [(component: "station_base")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "########",
                "#.....c#",
                "#..a..g#",
                "########",
            ],
            items: [(3, 2, "rpd")],
            // One length short of the socket: the pump at (5,1) regulates
            // the main at one atmosphere off the bottle's forty -- tg's own
            // shape, since a fastened bottle IS its line and a vent on a
            // forty-atmosphere main would out-blow the breach below.
            conduits: [
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (3, 2, "player_spawn"),
                (5, 1, "pump", "running", { "dir": "west" }),
                (6, 1, "connector_port", { "pipe": "west" }),
                (6, 1, "canister", { "blend": "canister_air" }),
                (3, 2, "apn"),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },

)]==],
    7
)

local p = t.join()
t.tick()

t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "rpd")))
t.run_ticks(2)
assert(t.hands(p).held == "rpd", "the RPD is in hand")
t.use_self(p)
t.tick()

assert(assert(conduit_matter.pressure(4, 1)) > 90.0, "the mapped main opens the shift charged")
assert(t.structure_at(3, 1) == nil, "and nothing stands where the vent will go")

-- ---- the refusal comes first ----
--
-- A vent owns its center length on its own layer, so the one place it
-- may NOT go is on top of the main it is meant to draw from. Same
-- sentence, same words, as the scrubber and the connector get.
arm(p, "Air Vent")
walk(p, "east") -- (4, 2), under the main
local _ = t.messages(p)
t.click_tile(p, 4, 1, -14, 14)
work()
assert(t.structure_at(4, 1) == nil, "a vent did not cover its center run")
assert(conduit_channels.at(4, 1, "pipe") == "l3", "and the raw run is intact")
assert(said(p, "Something is already under the floor here."), "the refusal names the occupancy")

-- ---- and then the machine ----
walk(p, "west") -- back to (3, 2)
t.click_tile(p, 3, 1, -14, 14)
work()
local vent = t.structure_at(3, 1)
assert(vent ~= nil and vent.id == "vent", "one click of the RPD built a vent")
assert(conduit_channels.at(3, 1, "pipe") == "", "a unary component is not pipe-over-pipe")
assert(conduit_matter.pressure(3, 1) == nil, "its own tile carries no run at all")
assert(
    t.ledger_has("StructureStep", "vent"),
    "and raising one is an attributed act, like every other machine"
)

-- Out of the crate it is RUNNING, which is what a vent is: there is no
-- handle on it and nothing for a player to have switched.
assert(vent.state == "blowing", "a vent with power is a vent that runs")

-- Tear the deck open beside the fan. There is no breach state anywhere
-- (CLAUDE.md): a hull breach is a floor that became space.
walk(p, "east") -- out of the way of the wind
assert(t.set_composition(2, 1, "bare"), "the deck opens")
t.run_seconds(20)
assert(
    assert(t.room_pressure(3, 1)) < SUPPLIES_UNDER,
    "the bay blew down past the vent's release line: " .. assert(t.room_pressure(3, 1))
)
assert(t.set_composition(2, 1, "plating"), "and the deck goes back")
t.tick()

local spent_before = assert(vessel.canister_pressure(6, 1))
t.run_seconds(40)
assert(
    assert(t.room_pressure(3, 1)) > SUPPLIES_UNDER,
    "the built vent worked its own tile back to one atmosphere: "
        .. assert(t.room_pressure(3, 1))
        .. " kPa"
)
assert(
    assert(t.room_pressure(3, 1)) <= ONE_ATM + 0.5,
    "and stopped there, the way a mapped one does: " .. assert(t.room_pressure(3, 1))
)
assert(
    assert(vessel.canister_pressure(6, 1)) < spent_before,
    "every mole of it came out of the bottle: "
        .. spent_before
        .. " -> "
        .. assert(vessel.canister_pressure(6, 1))
        .. " kPa"
)

-- ---------------------------------------------------------------
-- A FITTING, A WRENCH, AND THE SAME MACHINE BACK OUT AGAIN.
--
-- The other half of tg's universal atmospherics construction, on the
-- unpowered twin: `/obj/item/pipe/wrench_act` deletes the fitting and
-- spawns the machine, and `on_deconstruction` mints the fitting back
-- onto the tile (atmosmachinery.dm:511-520). Two seconds each way.
--
-- The bind is proved the only way a passive vent can be: it is a hole,
-- so foul the room and the surplus turns up in the run behind it.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "passive vent bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "########",
                "#a.....#",
                "#.....g#",
                "########",
            ],
            structures: [(3, 2, "player_spawn"), (1, 1, "apn")],
            items: [(3, 2, "wrench"), (3, 1, "passive_vent_fitting")],
            conduits: [
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],

)]==],
    7
)

local q = t.join()
t.tick()

local fitting = t.target_at(q, 3, 1, "passive_vent_fitting")
assert(fitting ~= nil, "the fitting is lying on the deck, targetable")
t.click(q, 3, 2, assert(t.target_at(q, 3, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(q).held == "wrench", "wrench in hand, which is the whole toolkit")

t.click(q, 3, 1, fitting)
t.run_seconds(2.5)
local hole = t.structure_at(3, 1)
assert(hole ~= nil and hole.id == "passive_vent", "the fitting became the machine")
assert(t.count_items("passive_vent_fitting") == 0, "and the fitting is spent")
assert(conduit_channels.at(3, 1, "pipe") == "", "the passive vent owns its center, like every unary")

-- It reaches the main beside it through one mouth, and it is a hole
-- both ways: over-pressure the tile it stands on and the surplus goes
-- down the line rather than staying in the room.
local net_before = pipe_moles(4, 1)
assert(net_before > 0.0, "the mapped run opens charged")
assert(t.foul_room(3, 1, "n2", 30.0), "thirty moles go into the vent's own tile")
t.run_seconds(20)
assert(
    pipe_moles(4, 1) > net_before + 1.0,
    "a fouled room pushes back INTO the line: "
        .. net_before
        .. " -> "
        .. pipe_moles(4, 1)
        .. " mol"
)

-- ---- and it comes up again ----
local _ = t.messages(q)
t.click(q, 3, 1, assert(t.target_at(q, 3, 1, "passive_vent")))
t.run_seconds(2.5)
assert(t.structure_at(3, 1) == nil, "the passive vent came up off the deck")
assert(said(q, "The passive vent comes up off the deck."), "narrated in the file's own words")
assert(
    t.count_items("passive_vent_fitting") == 1,
    "and it is a fitting you can bolt down somewhere else"
)
assert(t.ledger_has("StructureStep", "passive_vent", "gone"), "taking one up is on the record too")
