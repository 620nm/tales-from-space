local conduit_matter = require("@helpers/conduit_matter")
local atmos_cell = require("@helpers/atmos_cell")
local conduit_channels = require("@helpers/conduit_channels")

local ui_controls = require("@helpers/ui_controls")

-- Radiator pipe: the run that is SUPPOSED to leak heat.
--
-- Every other length on the station is a sealed tube. This one trades
-- with the air of the tile above it every pass, at the coefficient and
-- behind the deadband its kind declares -- both `content/lib/thermal.luau`,
-- and read back here through `t.conduit_law`. Two facts
-- make it a piece of kit rather than a leak:
--
--   * it joins only itself (tg's `HE_type_check`, he_pipes.dm:18-21),
--     so a cooling loop is a closed circuit and not a branch of the
--     distribution main -- and the junction is the one thing that opens
--     it (heat_exchange/junction.dm);
--   * it takes no paint, because tg fixes its color outright
--     (he_pipes.dm:15), the same rule the color adapter keeps.
--
-- WHAT A PLAYER CAUSES IS WHAT IS ASSERTED. That the joules a run pays
-- are exactly the joules the room takes, and that the audit closes over
-- a run venting into space, are engine mechanism and are pinned in Rust
-- (`crates/lunatic-server/src/sim/tests/conduction.rs`).
--
-- HOW "ONE NET OR TWO" IS ASSERTED: by MOLE COUNT, never by pressure.
-- Every run opens the shift at the same density and the conserving
-- rebuild keeps it that way, so a gauge does not move when a net
-- splits. Ask two tiles how much gas stands in the run under them and
-- you get the same answer if and only if they are the same run --
-- which is why both scenarios below give their two sides different
-- LENGTHS and then ask. (`tests/adapters_test.luau` does the same.)

-- The RPD's fitting dial key in `content/lib/dial_panel.luau`.
local RECIPE = "recipe"

local DISTRO = "l3"
local PIPE_M3 = 0.070
-- A color adapter's mouth is tg's UNARY_PIPE_VOLUME, half of the 70 L
-- length of pipe it is (pipes.dm:27-28); the junction is the same
-- primitive and the same volume.
local ADAPTER_PORT_M3 = 0.035
local T20C = 293.15
-- tg's TCMB (atmos_core.dm:27): the floor under every temperature, and
-- what space is.
local TCMB = 2.7

local function moles(kpa: number, m3: number)
    return kpa * 1000.0 * m3 / (8.314 * T20C)
end

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function said(p: number, line: string)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

local function walk(p: number, dir: "east" | "west" | "north" | "south")
    t.move(p, dir)
    t.run_ticks(5)
end

local function net_moles(x: number, y: number, layer: string)
    local gas = conduit_matter.gas(x, y, layer)
    assert(gas ~= nil, "there is a run under (" .. x .. ", " .. y .. ")")
    return (gas.n2 or 0.0) + (gas.o2 or 0.0)
end

-- ---------------------------------------------------------------
-- TWO KINDS TOUCHING ARE STILL TWO RUNS.
--
-- Three lengths of radiator pipe and two of ordinary pipe, laid
-- end to end on one layer with nothing between them. Every other rule
-- the station has says they are one net: same layer, both reaching, no
-- paint on either. They are not, and the mole counts say so.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "heat exchange seam",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "########",
            ],
            structures: [(6, 1, "player_spawn")],
            items: [(6, 1, "pipe_painter")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
    ],

)]==],
    7
)

local p = t.join()
t.tick()

assert(conduit_channels.at(3, 1, "pipe") == "l3", "the last radiator length is laid")
assert(conduit_channels.at(4, 1, "pipe") == "l3", "and the first ordinary one is right beside it")

local seam_kpa = assert(conduit_matter.pressure(1, 1))
assert(seam_kpa > 90.0, "both runs open the shift charged: " .. seam_kpa)

local exchange = net_moles(1, 1, DISTRO)
local ordinary = net_moles(5, 1, DISTRO)
near(exchange, moles(seam_kpa, 3 * PIPE_M3), 0.05, "three lengths of heat exchange")
near(ordinary, moles(seam_kpa, 2 * PIPE_M3), 0.05, "two of ordinary pipe")
assert(
    exchange > ordinary + 0.5,
    "and they are not one body of gas: " .. exchange .. " vs " .. ordinary
)
near(net_moles(3, 1, DISTRO), exchange, 0.001, "the tile at the seam is the long run")
near(net_moles(4, 1, DISTRO), ordinary, 0.001, "and the one next to it is the short one")

-- ---- and it takes no paint, and says so ----
--
-- tg fixes the color at `#404040` with FIXED_COLOUR_PRIORITY
-- (he_pipes.dm:15). A painter that silently changed nothing would be
-- the worst of both, so the refusal is spoken.
t.click(p, 6, 1, assert(t.target_at(p, 6, 1, "pipe_painter")))
t.run_ticks(2)
assert(t.hands(p).held == "pipe_painter", "painter in hand")
walk(p, "west")
walk(p, "west")
t.messages(p)
t.click_conduit(p, 3, 1, assert(t.conduit_instance(3, 1, "pipe", "l3")))
t.run_ticks(4)
assert(said(p, "That pipe has a color of its own."), "the painter says why")
assert(not t.ledger_has("ConduitPainted"), "and nothing reached the record")
near(net_moles(1, 1, DISTRO), exchange, 0.001, "the run is exactly as it was")

-- The ordinary run beside it still takes paint like any other, which is
-- what makes the refusal above about the KIND and not about the tile.
-- The painter's dial ships on omni, which is the color a run already
-- wears, so it is stepped once first.
t.use_self(p)
t.run_ticks(2)
t.click_conduit(p, 4, 1, assert(t.conduit_instance(4, 1, "pipe", "l3")))
t.run_ticks(4)
assert(t.ledger_has("ConduitPainted"), "ordinary pipe still paints")

-- ---------------------------------------------------------------
-- A JUNCTION WELDS THEM INTO ONE.
--
-- tg's junction is the one fitting that takes ordinary pipe on one side
-- and radiator pipe on the other (heat_exchange/junction.dm).
-- Two lengths of radiator, three of ordinary, and the thing between
-- them: one body of gas, and every tile says the same number.
--
-- Asked twice -- bolted down, then in the engineer's hands -- because a
-- test that only ever sees the joined case is testing the flood.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "junction",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "########",
            ],
            items: [(6, 2, "wrench")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],

            structures: [(6, 2, "player_spawn"), (3, 1, "radiator_junction")],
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

local j = t.join()
t.tick()

assert(assert(t.structure_at(3, 1)).id == "radiator_junction", "the map stood a junction there")

-- AND IT TURNED ITSELF ROUND TO FACE THE RIGHT WAY. The map spells no
-- direction, so the junction seats itself -- and geometry alone cannot
-- answer here, because a two-ended fitting on an east-west main reaches
-- the same two tiles pointing either way. What decides is which KIND
-- each end takes: the end at `dir` takes radiator pipe
-- (junction.dm:30-33), that run is west, so it points west and wears
-- the picture of a junction pointing west.
assert(
    assert(t.structure_at(3, 1)).sprite == "radiator_junction_w",
    "it faces its radiator side: " .. tostring(assert(t.structure_at(3, 1)).sprite)
)

local junction_kpa = assert(conduit_matter.pressure(1, 1))
local FUSED_M3 = 5 * PIPE_M3 + 2 * ADAPTER_PORT_M3
local joined = net_moles(1, 1, DISTRO)
near(joined, moles(junction_kpa, FUSED_M3), 0.05, "both kinds are one body of gas")
near(net_moles(6, 1, DISTRO), joined, 0.001, "the far end of the ordinary run agrees")

-- ---- take it out, and the kinds part again ----
t.click(j, 6, 2, assert(t.target_at(j, 6, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(j).held == "wrench", "wrench in hand")
for _ = 1, 3 do
    walk(j, "west")
end
t.click(j, 3, 1, assert(t.target_at(j, 3, 1, "radiator_junction")))
t.run_seconds(2.5)
assert(t.structure_at(3, 1) == nil, "the junction comes up off the deck")
assert(t.count_items("radiator_junction_fitting") == 1, "and hands its fitting back")

local radiator_side = net_moles(1, 1, DISTRO)
local plain_side = net_moles(6, 1, DISTRO)
near(radiator_side, moles(junction_kpa, 2 * PIPE_M3), 0.05, "two lengths of radiator, alone")
near(plain_side, moles(junction_kpa, 3 * PIPE_M3), 0.05, "three of ordinary, on theirs")
assert(plain_side > radiator_side + 0.5, "and they are two bodies of gas again")

-- ---------------------------------------------------------------
-- THE HEAT-EXCHANGE END TAKES NOTHING ELSE.
--
-- The same junction with ORDINARY pipe on both sides. tg type-checks
-- that end (junction.dm:30-33, `he_type_check` TRUE), so it binds
-- nothing at all rather than quietly taking the main -- and a junction
-- with only one end bound welds nothing. Two mains touching a junction
-- are still two mains, and the mole counts say so.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "junction on plain pipe",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "########",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [(6, 1, "player_spawn"), (3, 1, "radiator_junction")],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
    ],
)]==],
    7
)

t.join()
t.tick()

assert(assert(t.structure_at(3, 1)).id == "radiator_junction", "a junction between two plain mains")
local plain_kpa = assert(conduit_matter.pressure(1, 1))
local west = net_moles(1, 1, DISTRO)
local east = net_moles(6, 1, DISTRO)
-- Whichever way it seated itself, exactly one end could bind: the one
-- that takes ordinary pipe. So one main is two lengths plus a mouth and
-- the other is three lengths plus a mouth, or the reverse -- and they
-- are never the same number, which is the whole assertion.
near(
    west + east,
    moles(plain_kpa, 5 * PIPE_M3 + ADAPTER_PORT_M3),
    0.05,
    "five lengths and ONE mouth, not two: the other end bound nothing"
)
assert(
    math.abs(west - east) > 0.5,
    "and the two mains are not one body of gas: " .. west .. " vs " .. east
)

-- ---------------------------------------------------------------
-- A HOT RUN WARMS THE ROOM OVER IT, AND ORDINARY PIPE DOES NOT.
--
-- One sealed room with two runs under it on different layers: three
-- lengths of radiator pipe on layer 3 and three of ordinary pipe
-- on layer 2. Heat goes into BOTH -- `conduit_matter.heat` is a precondition
-- setter, not the mechanism -- and only one of them gives any of it up.
--
-- Read on both thermometers and on the run's own energy, because a
-- length that cooled without anything warming would read the same on
-- one of them.
-- ---------------------------------------------------------------
local L2 = "l2"
t.world(
    [==[(
    name: "heat exchange room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(2, 1, "player_spawn")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],

)]==],
    7
)

t.join()
t.tick()

near(
    assert(conduit_matter.temperature(1, 1, DISTRO)),
    T20C,
    0.5,
    "the radiator run opens at room temperature"
)
near(assert(conduit_matter.temperature(1, 1, L2)), T20C, 0.5, "and so does the ordinary one over it")
near(assert(t.room_temperature(2, 1)), T20C, 0.5, "as does the air")

-- Enough to matter, and far outside any deadband a kind could sensibly
-- declare, but nowhere near the 673 K where superconduction joins in.
conduit_matter.heat(1, 1, 12000.0, DISTRO)
conduit_matter.heat(1, 1, 12000.0, L2)
t.tick()
local hot_radiator = assert(conduit_matter.temperature(1, 1, DISTRO))
local hot_plain = assert(conduit_matter.temperature(1, 1, L2))
assert(hot_radiator > T20C + 50.0, "the radiator run is hot: " .. hot_radiator)
near(hot_plain, hot_radiator, 1.0, "and the ordinary run is exactly as hot")

local room_0 = assert(t.room_temperature(2, 1))
local pipe_0 = assert(conduit_matter.energy(1, 1, DISTRO))

t.run_seconds(30)

local settled_radiator = assert(conduit_matter.temperature(1, 1, DISTRO))
local settled_plain = assert(conduit_matter.temperature(1, 1, L2))
assert(settled_radiator < hot_radiator - 20.0, "the radiator run gave heat up: " .. settled_radiator)
near(settled_plain, hot_plain, 1.0, "the ordinary run gave up none of its own")
-- The same joules go into a cell whose air holds CELL_VOLUME_M3 times the
-- 1 m3 cell's heat, so the room's rise is a third of the 1 m3 rise: 0.5 K / 3.
assert(
    assert(t.room_temperature(2, 1)) > room_0 + 0.5 / atmos_cell.CELL_VOLUME_M3,
    "and the room felt it: " .. room_0 .. " -> " .. assert(t.room_temperature(2, 1))
)

-- What LEFT the run is the reading a spec can hold honestly: the deck
-- under a sealed room radiates to the sky on its own clock
-- (../lunatic/docs/matter-world/thermal.md, 5d), so the room's own book
-- is not closed over this transfer alone. That the joules the run pays
-- are exactly the joules the room takes is pinned in Rust, against the
-- matter world's audit (`sim/tests/conduction.rs`).
assert(
    assert(conduit_matter.energy(1, 1, DISTRO)) < pipe_0,
    "the run is poorer by what it gave: "
        .. pipe_0
        .. " J -> "
        .. assert(conduit_matter.energy(1, 1, DISTRO))
        .. " J"
)

-- ---- the deadband ----
--
-- Conduction stops once the two sides are within the band the KIND
-- declares (`min_delta_k`, ../lunatic/docs/atmos/thermal.md). The band
-- is the pack's own tuning and belongs to `content/lib/thermal.luau`,
-- so this asks the engine what was declared rather than spelling a
-- number that the tuning would then have to keep in step.
local BAND = assert(t.conduit_law("pipe", "radiator_pipe")).min_delta_k
assert(BAND ~= nil and BAND > 0.0, "the exchange pipe declares a band: " .. tostring(BAND))

local shed_fast = hot_radiator - settled_radiator
t.run_seconds(60)
local parked_pipe = assert(conduit_matter.temperature(1, 1, DISTRO))
local parked_room = assert(t.room_temperature(2, 1))
assert(
    math.abs(parked_pipe - parked_room) <= BAND,
    "the two close to within the band: " .. parked_pipe .. " vs " .. parked_room
)

-- And there they stay. The deck under a sealed room goes on radiating
-- to the sky, so the air keeps drifting down and the gap reopens by
-- fractions -- but the run tracks it at a crawl instead of chasing the
-- air to equality, which is the whole of what a deadband buys.
t.run_seconds(120)
local drift = math.abs(assert(conduit_matter.temperature(1, 1, DISTRO)) - parked_pipe)
assert(
    drift < shed_fast / 10.0,
    "the run has all but stopped: "
        .. drift
        .. " K in 120 s against "
        .. shed_fast
        .. " K in the first 30"
)

-- The run came down to the band's edge and stopped THERE: it is still
-- the warmer of the two, by most of a band, however narrow the band is.
-- A run that crossed its room would be a deadband that had stopped
-- holding, which is the failure this catches whatever the number is.
local gap = assert(conduit_matter.temperature(1, 1, DISTRO)) - assert(t.room_temperature(2, 1))
assert(
    gap >= BAND / 2.0,
    "and the two never meet: " .. gap .. " K still between them, band " .. BAND
)

-- ---------------------------------------------------------------
-- AN EXTERIOR LOOP DUMPS ITS HEAT INTO SPACE.
--
-- The reason this pipe exists. tg's space is an open turf whose air is
-- the immutable space mixture, so a length laid where the deck is open
-- conducts against TCMB and never warms it back (`_open.dm:495-499`,
-- `immutable_mixtures.dm:45-49`, and the empty `TakeTemperature`
-- override at `space.dm:88`). A mapper may run pipe out there; a player
-- may not.
--
-- Two identical hot runs, one inside and one outside, and only one of
-- them has anywhere to put its heat.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "radiator",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
                "     ",
            ],
            structures: [(1, 1, "player_spawn")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 1, y: 3, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 2, y: 3, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        "_____",
    ],

)]==],
    7
)

t.join()
t.tick()

assert(conduit_channels.at(1, 3, "pipe") == "l3", "a length runs out over the hull")
conduit_matter.heat(1, 1, 12000.0, DISTRO)
conduit_matter.heat(1, 3, 12000.0, DISTRO)
t.tick()

local inside_0 = assert(conduit_matter.temperature(1, 1, DISTRO))
local outside_0 = assert(conduit_matter.temperature(1, 3, DISTRO))
near(outside_0, inside_0, 1.0, "both runs start equally hot")
assert(outside_0 > T20C + 50.0, "and hot enough to clear the band")

t.run_seconds(30)

local inside_1 = assert(conduit_matter.temperature(1, 1, DISTRO))
local outside_1 = assert(conduit_matter.temperature(1, 3, DISTRO))
assert(outside_1 < outside_0 - 20.0, "the exposed run sheds: " .. outside_1)
assert(
    outside_1 < inside_1 - 5.0,
    "and sheds faster than the one indoors, which can only warm the air"
        .. " it is under: "
        .. outside_1
        .. " vs "
        .. inside_1
)
-- Space is a SINK, not a partner: it never warms, so an exposed run
-- does not meet the void half way -- it goes all the way down to the
-- band above TCMB and parks there. Nothing inside the hull can take a
-- run below the air it is under, which is the difference.
assert(outside_1 < T20C, "past room temperature already: " .. outside_1)
t.run_seconds(240)
local floored = assert(conduit_matter.temperature(1, 3, DISTRO))
assert(floored < TCMB + 20.0, "it comes to rest just above TCMB: " .. floored)
assert(floored >= TCMB, "and never below it")
t.run_seconds(240)
near(assert(conduit_matter.temperature(1, 3, DISTRO)), floored, 0.001, "and stays there")

-- ---------------------------------------------------------------
-- THE SHELF AND THE DISPENSER OFFER IT.
--
-- tg's "Heat Exchange" category (`GLOB.atmos_pipe_recipes`,
-- _globalvars/lists/pipe_recipes.dm:29-34). tg lists Pipe, Manifold and
-- 4-Way Manifold as three objects; a length's shape is derived from
-- what it joins here, so one "Pipe" entry covers all three, and the
-- plate tg lists last was already on the shelf.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "heat exchange shelf",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#####",
                "#o..#",
                "#a.g#",
                "#####",
            ],
            structures: [(3, 1, "player_spawn"), (1, 2, "apn")],
            items: [(3, 1, "rpd")],
            machines: [(2, 1, "pipe_dispenser")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local e = t.join()
t.tick()

-- ---- the machine on the wall ----
t.click(e, 2, 1, assert(t.target_at(e, 2, 1)))
t.tick()
local shelf: { [string]: ui_controls.Record } = {}
local shelf_data = ui_controls.record(ui_controls.state(e).data)
for _, rec in ipairs(ui_controls.rows(shelf_data.products)) do
    local product = rec.item
    assert(type(product) == "string", "the shelf row names a product")
    shelf[product] = rec
end
assert(shelf.radiator_pipe, "the dispenser stocks a length of radiator pipe")
assert(shelf.radiator_pipe.category == "Heat Exchange", "under tg's own heading")
assert(shelf.radiator_pipe.label == "Pipe", "by tg's own word for it")
assert(shelf.radiator_junction_fitting.label == "Junction", "and the junction beside it")
assert(shelf.radiator_junction_fitting.category == "Heat Exchange")
assert(
    shelf.heat_exchanger_fitting.category == "Heat Exchange",
    "with the plate that was already there"
)
t.ui_close(e)
t.run_ticks(2)

-- ---- and the gun in your hand ----
t.click(e, 3, 1, assert(t.target_at(e, 3, 1, "rpd")))
t.run_ticks(2)
assert(t.hands(e).held == "rpd", "the RPD is in hand")
t.use_self(e)
t.tick()

local offered: { [string]: unknown } = {}
local data = ui_controls.record(ui_controls.state(e).data)
for _, dial in ipairs(ui_controls.rows(data.dials)) do
    if dial.key == RECIPE then
        for _, opt in ipairs(ui_controls.rows(dial.options)) do
            if opt.group == "Heat Exchange" then
                offered[ui_controls.text(opt.label)] = opt.icon
            end
        end
    end
end
assert(offered["Pipe"] == "radiator_pipe", "the shelf offers a length, with its own picture")
assert(offered["Junction"] == "radiator_junction_loose", "and the junction that meets ordinary pipe")

-- ---------------------------------------------------------------
-- A SUBMERGED RADIATOR SHEDS HEAT FAR FASTER THAN ONE IN AIR.
--
-- Two sealed pockets beside each other, each holding a 2-tile
-- radiator loop charged to the same high temperature. The south
-- pocket is flooded to 150 L/tile of liquid water, exceeding
-- `radiator_submersion_volume_m3`; the north pocket holds dry air.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "submerged radiator",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "####",
                "#..#",
                "####",
                "#..#",
                "####",
            ],
            structures: [(1, 1, "player_spawn")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 1, y: 3, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 2, y: 3, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
            ],
            painted: [
                (1, 3, "bath"),
                (2, 3, "bath"),
            ],
        ),
    ],
    roof: [
        "....",
        "....",
        "....",
        "....",
        "....",
    ],
    blends: {
        "bath": (rows: [("water", 8326.5), ("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total),
    },
)]==],
    7
)
t.join()
t.tick()
conduit_matter.heat(1, 1, 12000.0, DISTRO)
conduit_matter.heat(1, 3, 12000.0, DISTRO)
t.tick()
local air_start_k = assert(conduit_matter.temperature(1, 1, DISTRO))
local wet_start_k = assert(conduit_matter.temperature(1, 3, DISTRO))
t.run_seconds(2)
local air_drop_k = air_start_k - assert(conduit_matter.temperature(1, 1, DISTRO))
local wet_drop_k = wet_start_k - assert(conduit_matter.temperature(1, 3, DISTRO))
assert(
    wet_drop_k > air_drop_k * 2.5,
    "submerged radiator sheds heat far faster than dry air: wet drop "
        .. wet_drop_k
        .. " K vs air drop "
        .. air_drop_k
        .. " K"
)

-- ---------------------------------------------------------------
-- A JUNCTION BESIDE A LAYER ADAPTER TURNS ITS NORMAL SIDE TOWARD IT.
--
-- `layer_adapter` declares uniform `joins = "standard"`. A silent
-- `radiator_junction` placed beside a lone `layer_adapter` turns its
-- normal (`NODE_BACK`) side toward it (facing away), and between a
-- `layer_adapter` and radiator pipe it welds them into one net. An
-- explicitly aimed junction with its HE side facing the adapter refuses
-- to weld.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "junction beside lone layer adapter",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#######",
            ],
            structures: [
                (1, 1, "player_spawn"),
                (3, 1, "layer_adapter", { "dir": "east" }),
                (4, 1, "radiator_junction"),
            ],
        ),
    ],
    roof: [".......", ".......", "......."],
)]==],
    7
)
t.join()
t.tick()
assert(
    assert(t.structure_at(4, 1)).sprite == "radiator_junction_e",
    "silent junction beside lone west layer_adapter turns normal side west (faces east): "
        .. tostring(assert(t.structure_at(4, 1)).sprite)
)

for _, case in {
    { label = "silent welded", props = "", welded = true },
    { label = "explicit HE side refuses", props = [[, { "dir": "west" }]], welded = false },
} do
    local map = [==[(
        name: "junction and layer adapter seam",
        legend: {
            '.': (composition: (components: [(component: "station_base")])),
            '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        },
        levels: [
            (
                rows: [
                    "#########",
                    "#.......#",
                    "#########",
                ],
                structures: [
                    (1, 1, "player_spawn"),
                    (3, 1, "layer_adapter", { "dir": "east" }),
                    (4, 1, "radiator_junction"]==] .. case.props .. [==[),
                ],
                conduits: [
                    (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                    (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                    (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                    (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                    (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                ],
            ),
        ],
        roof: [".........", ".........", "........."],
    )]==]
    t.world(map, 7)
    t.join()
    t.tick()
    local std_m = net_moles(1, 1, DISTRO)
    local rad_m = net_moles(7, 1, DISTRO)
    local seam_p = assert(conduit_matter.pressure(1, 1))
    if case.welded then
        assert(
            assert(t.structure_at(4, 1)).sprite == "radiator_junction_e",
            case.label .. ": junction faces east away from layer_adapter"
        )
        near(std_m, rad_m, 0.001, case.label .. ": standard through adapter welds with radiator")
        near(
            std_m,
            moles(seam_p, 5 * PIPE_M3 + 2 * 0.020 + 2 * ADAPTER_PORT_M3),
            0.05,
            case.label .. ": volume covers all lengths, adapter mouth, and junction"
        )
    else
        assert(
            math.abs(rad_m - std_m) > 0.1,
            case.label .. ": HE side facing layer_adapter does not weld: " .. std_m .. " vs " .. rad_m
        )
        near(rad_m, moles(seam_p, 3 * PIPE_M3), 0.05, case.label .. ": radiator side stays separate")
    end
end
