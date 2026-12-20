local conduit_matter = require("@helpers/conduit_matter")
local conduit_channels = require("@helpers/conduit_channels")

local composition = require("@helpers/composition")

-- Plumbing, from both ends: a player runs a line and pulls it up, and
-- gas crosses a station through the line somebody else already ran.
--
-- Layer masks are tg's five piping layers; 4 is layer 3, the
-- distribution run.
local DISTRO = "l3"

local function said(p, want)
    for _, m in ipairs(t.messages(p)) do
        if m == want then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------
-- Laying and pulling. The room is bare plating, because pipe goes
-- UNDER the deck and a finished floor is refused.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "plumbing",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#.o.#",
                "#...#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [
                (1, 1, "pipe"),
                (3, 3, "wrench"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local p = t.join()
t.tick()

-- Pick up the coil of pipe and run three lengths west to east.
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "pipe")))
t.run_ticks(2)
for _, x in ipairs({ 1, 2, 3 }) do
    t.click_tile(p, x, 1, -14, 14)
    t.run_seconds(1.5)
end
assert(conduit_channels.at(1, 1, "pipe") == "l3", "a length went down at the west end")
assert(conduit_channels.at(2, 1, "pipe") == "l3", "and through the middle")
assert(conduit_channels.at(3, 1, "pipe") == "l3", "and out the east end")
assert(t.ledger_has("ConduitPlaced"), "every length is on the record")

-- The finished floor in the middle of the room refuses a length: pipe
-- is subfloor work and the tile has to be open.
local _ = t.messages(p)
t.click_tile(p, 2, 2, -14, 14)
t.run_ticks(4)
assert(conduit_channels.at(2, 2, "pipe") == "", "no length under a finished floor")
assert(
    not said(p, "The floor is in the way. Pry the tile up first."),
    "an inapplicable target does not invoke the held pipe handler"
)

-- A run a player builds starts empty -- nobody filled it.
assert(conduit_matter.pressure(2, 1) ~= nil, "the run is a real net")
assert(assert(conduit_matter.pressure(2, 1)) < 1.0, "and it is empty until something fills it")

-- Unwrench the middle: the run parts in two and gives back a length.
t.drop(p)
t.run_ticks(2)
t.click(p, 3, 3, assert(t.target_at(p, 3, 3, "wrench"))) -- wrench
t.run_ticks(2)
t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l3")))
t.run_seconds(1.5)
assert(conduit_channels.at(2, 1, "pipe") == "", "the middle length came up")
assert(conduit_channels.at(1, 1, "pipe") == "l3", "the ends stayed")
assert(conduit_channels.at(3, 1, "pipe") == "l3")
assert(t.count_items("pipe") > 0, "and it is a length you can lay again")
assert(t.ledger_has("ConduitRemoved"), "pulling a line is on the record too")

-- A wrench used on the exact loose pipe atom fastens that item; it does not
-- try to pick it up into the already occupied hand, nor choose some other
-- thing lying on the tile. The pulled east-west layer crosses a north-south
-- length on another piping layer, so this also pins both per-item state and
-- the valid different-layer coexistence.
t.world(
    [==[(
    name: "fasten exact loose pipe",
    legend: { '.': (composition: (components: [(component: "station_base")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [(2, 2, "wrench"), (2, 1, "screwdriver")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 4),
                (x: 2, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 12),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 3),
                (x: 3, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 8),
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 1),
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

local f = t.join()
t.tick()
t.click(f, 2, 2, assert(t.target_at(f, 2, 2, "wrench")))
t.run_ticks(2)
t.click_conduit(f, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l2")))
t.run_seconds(1.5)
assert(conduit_channels.at(2, 1, "pipe") == "l3", "only the named layer came out")
assert(t.conduit_dirs(2, 1, "pipe", "l3") == 3, "the crossing layer kept its own facing")
assert(t.count_items("pipe") == 1, "one exact loose length was returned")

local loose = t.target_at(f, 2, 1, "pipe")
assert(loose ~= nil, "the returned length has a clickable identity")
t.click(f, 2, 1, loose)
t.run_seconds(1.5)
assert(conduit_channels.at(2, 1, "pipe") == "l2,l3", "the loose layer was fastened beside the crossing")
assert(t.conduit_dirs(2, 1, "pipe", "l2") == 12, "its east-west directional mask survived")
assert(t.conduit_dirs(2, 1, "pipe", "l3") == 3, "the other layer was not rewritten")
assert(t.count_items("pipe") == 0, "that exact one-piece item was consumed")
assert(t.hands(f).held == "wrench", "the active wrench remains in hand")
local lying = t.items_at(2, 1)
assert(#lying == 1 and lying[1] == "screwdriver", "the unrelated loose item remains")
assert(t.ledger_has("ItemConsumed", "pipe"), "the conversion is on the record")

-- Two engineers may finish turning their wrenches on the same loose stack in
-- the same simulation tick. Script continuations are collected before their
-- effects land, so the success sound/message must be part of the atomic
-- effect: one layer wins, one unit is spent, and only that winner reports it.
t.world(
    [==[(
    name: "one winning pipe wrench",
    legend: { '.': (composition: (components: [(component: "station_base")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn"), (2, 2, "player_spawn")],
            items: [(1, 2, "wrench"), (3, 2, "wrench"), (2, 1, "pipe")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    11
)

local a = t.join()
local b = t.join()
t.tick()
t.click(a, 1, 2, assert(t.target_at(a, 1, 2, "wrench")))
t.click(b, 3, 2, assert(t.target_at(b, 3, 2, "wrench")))
t.run_ticks(2)
local contested = t.target_at(a, 2, 1, "pipe")
assert(contested ~= nil, "both engineers aim at the same exact stack")
local _ = t.messages(a)
_ = t.messages(b)
_ = t.sounds(a)
_ = t.sounds(b)
t.click(a, 2, 1, contested)
t.click(b, 2, 1, assert(t.target_at(b, 2, 1, "pipe")))
t.tick()
_ = t.messages(a) -- discard both honest start messages
_ = t.messages(b)
t.run_seconds(1.5)

local function count(list, want)
    local n = 0
    for _, value in ipairs(list) do
        if value == want then
            n = n + 1
        end
    end
    return n
end

local successes = count(t.messages(a), "You fasten the pipe into place.")
    + count(t.messages(b), "You fasten the pipe into place.")
assert(
    successes == 1,
    "only the topology winner narrates success: "
        .. table.concat(t.messages(a), " | ")
        .. " / "
        .. table.concat(t.messages(b), " | ")
        .. " channels="
        .. conduit_channels.at(2, 1, "pipe")
        .. " items="
        .. t.count_items("pipe")
)
assert(count(t.sounds(a), "ratchet") == 1, "the room hears one winning ratchet")
assert(count(t.sounds(b), "ratchet") == 1, "every listener hears that same one ratchet")
assert(conduit_channels.at(2, 1, "pipe") == "l3", "one distribution length landed")
assert(#t.ledger_rows("ConduitPlaced") == 1, "one topology mutation was recorded")
assert(#t.ledger_rows("ItemConsumed") == 1, "only one stack unit was spent")
assert(t.hands(a).held == "wrench" and t.hands(b).held == "wrench", "both active tools remain held")

-- ---------------------------------------------------------------
-- What the plumbing is FOR. A hall and a sealed closet with no door
-- and no shared wall face -- the only thing crossing between them is
-- a pipe run, and it stops one tile short.
--
-- The closet is opened to space and empties, welded shut again, and
-- then an engineer lays the one length that finishes the line. A
-- passive vent at each end is an open hole between run and room, so
-- gas goes where the pressure says. Nothing here can MAKE air: if
-- the closet comes back to life, the hall paid for it.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "transfer",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "##############",
                "#..........#.#",
                "#..........#.#",
                "#..........#.#",
                "##############",
            ],
            items: [(12, 2, "welder"), (12, 3, "pipe")],
            conduits: [
                (x: 6, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 9, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 10, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 11, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [(12, 2, "player_spawn"), (5, 2, "passive_vent"), (12, 2, "passive_vent")],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
    ],
)]==],
    7
)
local q = t.join()
t.tick()

-- The mapped run is commissioned, unlike the one built above, and it
-- runs toward the wall between the two rooms. It stops one tile short
-- of that wall: the closet's vent has nothing to draw from yet.
assert(assert(conduit_matter.pressure(8, 3)) > 90.0, "a mapped line is handed over charged")
assert(assert(t.room_pressure(12, 1)) > 90.0, "and both rooms start breathable")
assert(composition.matches(11, 3, { "station_base", "wall" }), "the line runs under a wall")
assert(conduit_matter.pressure(12, 3) == nil, "but stops short of the closet")

-- Take the length of pipe FIRST and park it in the other hand: a hand
-- is the one place a decompression cannot take it from.
t.click(q, 12, 3, assert(t.target_at(q, 12, 3, "pipe")))
t.run_ticks(2)
t.swap_hands(q)
t.run_ticks(2)

-- Open the closet to space. Nothing feeds it, so it empties.
t.click(q, 12, 2, assert(t.target_at(q, 12, 2, "welder"))) -- the welder, underfoot
t.use_self(q)
t.tick()
assert(t.set_composition(12, 1, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(6)
assert(t.is_breached(12, 1), "the deck opened the closet")
local emptied = assert(t.room_pressure(12, 3))
assert(emptied < 25.0, "the closet emptied: " .. emptied)

-- Seal it again by hand. Now it is a sealed vacuum with a dead vent.
t.click_tile(q, 12, 1, -14, 14)
t.run_seconds(4.5)
assert(not t.is_breached(12, 1), "welded shut")
t.run_seconds(10)
assert(
    assert(t.room_pressure(12, 3)) < 25.0,
    "and a sealed vacuum stays a vacuum while the line stops short"
)

-- Finish the plumbing: one length on the tile south of the vent, where
-- the mapped main stops on the far side of the bulkhead, and the closet
-- is on the distribution line through the vent's own mouth.
--
-- The walk back is not ceremony. The decompression dragged the engineer
-- north onto the hole's own tile ("The rushing air drags you north!"):
-- one tile in, the wind peaks near 0.54 Pa, over `wind_drag_pa`
-- (content/tuning.luau), and reach is reach -- a job interrupted by the
-- hull opening is a job you have to walk back to. Two tiles in, where
-- the pipe lay, the wind peaks near 0.23 Pa, under `wind_slide_pa`.
t.swap_hands(q)
t.run_ticks(2)
t.move(q, "south")
t.run_ticks(5)
t.click_tile(q, 12, 3, -14, 14)
t.run_seconds(1.5)
assert(conduit_channels.at(12, 3, "pipe") == "l3", "the last length went down")
assert(conduit_matter.pressure(12, 3) ~= nil, "and the vent has a run to draw on")

t.run_seconds(60)
local west_end = assert(t.room_pressure(2, 1))
local east_end = assert(t.room_pressure(12, 3))
assert(east_end > 40.0, "the line repressurized the closet: " .. east_end)
assert(west_end < 100.0, "and it came out of the hall, not from nowhere: " .. west_end)
assert(
    math.abs(west_end - east_end) < 20.0,
    "the two settle near each other: " .. west_end .. " vs " .. east_end
)

-- The rooms never touched. Gas crossed because a pipe crosses, and for
-- no other reason.
assert(composition.matches(11, 1, { "station_base", "wall" }), "the rooms are sealed from each other")
assert(composition.matches(11, 3, { "station_base", "wall" }))

-- ---------------------------------------------------------------
-- ---------------------------------------------------------------
-- LAYERS. tg has five piping layers with 3 the default
-- (__DEFINES/atmospherics/atmos_piping.dm:78-80), and two pipes on
-- different layers do not connect (atmosmachinery.dm:350) -- which is
-- the whole reason a station can run a distribution main and a waste
-- line down the same corridor.
--
-- The proof is gas, not topology. A mapped run is handed over
-- commissioned; a run a player builds during the shift starts empty.
-- Lay a fresh length straight through a charged main on a DIFFERENT
-- layer: if the two joined, the new one would come up pressurized.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "crossing",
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
                "#...#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [(2, 2, "pipe"), (1, 2, "wrench")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
assert(assert(conduit_matter.pressure(2, 1, DISTRO)) > 90.0, "the mapped main is charged")

-- Pick the pipe up and walk the dial round from 3 to 1, tg's
-- 1->2->3->4->5->1 cycle (construction.dm:438-445).
t.click(e, 2, 2, assert(t.target_at(e, 2, 2, "pipe")))
t.run_ticks(2)
local _ = t.messages(e)
t.use_self(e)
t.run_ticks(2)
assert(said(e, "Pipe layer set to 4."), "the dial steps up")
t.use_self(e)
t.run_ticks(2)
assert(said(e, "Pipe layer set to 5."), "and up")
t.use_self(e)
t.run_ticks(2)
assert(said(e, "Pipe layer set to 1."), "and wraps at the top")
assert(t.ledger_has("ModeSet"), "which layer you chose is on the record")

-- A length on layer 1, straight through the charged layer-3 main.
t.click_tile(e, 2, 1, -14, 14)
t.run_seconds(1.5)
assert(conduit_channels.at(2, 1, "pipe") == "l1,l3", "both layers are under the tile: " .. conduit_channels.at(2, 1, "pipe"))
assert(assert(conduit_matter.pressure(2, 1, DISTRO)) > 90.0, "the main is still charged")
assert(conduit_matter.pressure(2, 1, "l1") ~= nil, "and the new length is a real net")
assert(
    assert(conduit_matter.pressure(2, 1, "l1")) < 1.0,
    "which is empty, because it never touched the main: " .. assert(conduit_matter.pressure(2, 1, "l1"))
)

-- One pull, one length: the wrench takes the layer the alpha-tested
-- sprite names and leaves what is plumbed beneath it.
t.drop(e)
t.run_ticks(2)
t.click(e, 1, 2, assert(t.target_at(e, 1, 2, "wrench"))) -- the wrench
t.run_ticks(2)
t.click_conduit(e, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l3")))
t.run_seconds(1.5)
assert(conduit_channels.at(2, 1, "pipe") == "l1", "the main came up and layer 1 stayed: " .. conduit_channels.at(2, 1, "pipe"))
assert(conduit_channels.at(1, 1, "pipe") == "l3", "and the rest of the main is untouched")

-- ---------------------------------------------------------------
-- Josh's ruling: "two pipes can carry poison and oxygen and run
-- parallel -- they must NOT intersect. This is precisely where pipes
-- differ from wires, which basically always want to connect."
--
-- Two straight mains, adjacent columns, the SAME piping layer, each
-- aimed north-south (`pipe_facing` dirs 3 = N|S). Pipe joins pipe only
-- where BOTH lengths reach toward each other -- tg's
-- connection_check -- so these two never meet. One of them has a
-- passive vent over it; the other has nothing. Open the room to space
-- and the vented main empties into the vacuum while its neighbor, one
-- tile away on the same layer, stays exactly as charged as it started.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "parallel mains",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 3),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 11),
                (x: 3, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 3),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 3),
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 3),
                (x: 4, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 3),
            ],

            structures: [(1, 1, "player_spawn"), (2, 2, "passive_vent")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)
t.join()
t.tick()

assert(assert(conduit_matter.pressure(3, 2)) > 90.0, "both mains are handed over charged")
assert(assert(conduit_matter.pressure(4, 2)) > 90.0)

-- Open the room to space. The vented main drains through its hole.
assert(t.set_composition(1, 1, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(6)
assert(t.is_breached(1, 1), "the room is open to space")
t.run_seconds(40)

local vented = assert(conduit_matter.pressure(3, 2))
local neighbor = assert(conduit_matter.pressure(4, 2))
assert(vented < 25.0, "the vented main emptied: " .. vented)
assert(
    neighbor > 90.0,
    "and its parallel neighbor, one tile away on the same layer, never "
        .. "lost a mole: "
        .. neighbor
)

-- The control. The identical map with NO facings authored is the old
-- rule: every length reaches every way, the two columns are one slab
-- of pipe, and the vent drains both. That is the topology plain
-- adjacency could not stop expressing, and the reason for the field.
t.world(
    [==[(
    name: "parallel mains, unaimed",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [(1, 1, "player_spawn"), (2, 2, "passive_vent")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)
t.join()
t.tick()
assert(t.set_composition(1, 1, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(6)
t.run_seconds(40)
assert(
    assert(conduit_matter.pressure(4, 2)) < 25.0,
    "unaimed, the second column is the same net and drains too: " .. assert(conduit_matter.pressure(4, 2))
)

-- ---------------------------------------------------------------
-- A loose length follows the same occupancy rule as the RPD. Every
-- atmos component owns its center on its own layer; a component on
-- another layer is still a valid crossing.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "hand-laid component occupancy",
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
                "#...#",
                "#...#",
                "#####",
            ],
            items: [(2, 2, "pipe"), (3, 2, "wrench"), (1, 2, "vent_fitting")],
            structures: [
                (2, 2, "player_spawn"),
                (1, 1, "vent.layer3"),
                (2, 1, "air_scrubber.layer3"),
                (3, 1, "manual_valve"),
                (1, 3, "vent"),
                (2, 3, "air_scrubber"),
                (3, 3, "manual_valve", { "channel": "l2" }),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local h = t.join()
t.tick()

-- A loose vent_fitting bolts down on layer 4, matching `vent`'s own default.
t.click(h, 3, 2, assert(t.target_at(h, 3, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(h).held == "wrench", "wrench in hand")
t.click(h, 1, 2, assert(t.target_at(h, 1, 2, "vent_fitting")))
t.run_seconds(2.5)
local built_vent = t.structure_at(1, 2)
assert(built_vent ~= nil and built_vent.id == "vent", "vent_fitting bolts down into a vent")

t.swap_hands(h)
t.click(h, 2, 2, assert(t.target_at(h, 2, 2, "pipe")))
t.run_ticks(2)
assert(t.hands(h).held == "pipe", "pipe in hand")

-- Layer 3 (pipe default): blocked by L3 variants and L3 manual_valve, crosses L2.
for _, x in { 1, 2, 3 } do
    local _ = t.messages(h)
    t.click_tile(h, x, 1, -14, 14)
    t.run_seconds(1.5)
    assert(conduit_channels.at(x, 1, "pipe") == "", "no raw L3 pipe appeared under L3 component at " .. x)
    local messages = t.messages(h)
    assert(
        #messages == 0,
        "the blocked layer stays undisclosed at " .. x .. "; got " .. table.concat(messages, " | ")
    )
end

t.click_tile(h, 3, 3, -14, 14)
t.run_seconds(1.5)
assert(conduit_channels.at(3, 3, "pipe") == "l3", "layer 3 crosses a layer-2 component")

-- Layer 4 (l3 -> l4): blocked by default `vent` and wrench-built `vent_fitting`.
t.use_self(h)
t.tick()
for _, tile in { { x = 1, y = 3 }, { x = 1, y = 2 } } do
    local _ = t.messages(h)
    t.click_tile(h, tile.x, tile.y, -14, 14)
    t.run_seconds(1.5)
    assert(conduit_channels.at(tile.x, tile.y, "pipe") == "", "no L4 pipe appeared under default L4 vent")
    local messages = t.messages(h)
    assert(#messages == 0, "the blocked L4 layer stays undisclosed; got " .. table.concat(messages, " | "))
end

-- Layer 2 (l4 -> l5 -> l1 -> l2): blocked by default `air_scrubber`.
for _ = 1, 3 do
    t.use_self(h)
    t.tick()
end
local _ = t.messages(h)
t.click_tile(h, 2, 3, -14, 14)
t.run_seconds(1.5)
assert(conduit_channels.at(2, 3, "pipe") == "", "no L2 pipe appeared under default L2 air_scrubber")
local scrubber_messages = t.messages(h)
assert(
    #scrubber_messages == 0,
    "the blocked L2 layer stays undisclosed; got " .. table.concat(scrubber_messages, " | ")
)

-- Back to layer 3 (l2 -> l3): crosses default L4 vents and default L2 air_scrubber.
t.use_self(h)
t.tick()
for _, tile in { { x = 1, y = 3 }, { x = 1, y = 2 }, { x = 2, y = 3 } } do
    t.click_tile(h, tile.x, tile.y, -14, 14)
    t.run_seconds(1.5)
    assert(
        conduit_channels.at(tile.x, tile.y, "pipe") == "l3",
        "layer 3 crosses off-layer room device at (" .. tile.x .. ", " .. tile.y .. ")"
    )
end
