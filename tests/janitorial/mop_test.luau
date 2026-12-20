local composition = require("@helpers/composition")

-- Mopping: the one gesture on the station that takes a liquid OFF a
-- deck. Everything else a crewman can do with a puddle puts one there.
--
-- A mop is a vessel and a tile is a body of matter, so this is the pour
-- every vessel already does with the ends swapped: the deck fills the
-- head, the head is wrung out into whatever you point it at. What that
-- buys is the claim below -- the water that leaves the tile ARRIVES in
-- the mop, and the water that leaves the mop arrives in the beaker, and
-- the station is holding the same three liters at the end of it as at
-- the start.
--
-- The stroke is the HEAD, not a dose: what one pass lifts is what a
-- quarter-liter mop can hold, so a flood takes as many strokes as it
-- takes, each tg's second and a half (mop.dm:22).
t.world(
    [==[(
    name: "wet deck",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            painted: [(2, 1, "water_3l")],
            structures: [(1, 1, "player_spawn")],
            items: [
                (1, 1, "mop"),
                (1, 1, "beaker_bluespace"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
    // Three liters standing on one tile: 55.51 mol of water is a liter
    // of it, and the two air rows ride along because a painted tile
    // holds what the blend says and nothing else -- a flooded deck is
    // not a decompressed one.
    blends: {
        "water_3l": (rows: [("water", 166.53), ("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: total),
    },
)]==],
    0
)

local p = t.join()
t.tick()

local mop = assert(t.target_at(p, 1, 1, "mop"))
local beaker = assert(t.target_at(p, 1, 1, "beaker_bluespace"))

-- A quarter of a liter is the head, which is the whole of what one
-- stroke can lift.
local HEAD_L = 0.25

-- The strokes take seconds, and a puddle spreads while they do, so the
-- puddle is everything standing on the three tiles.
local function puddle()
    local standing = 0
    for x = 1, 3 do
        standing = standing + (assert(t.room_liquid(x, 1)).water or 0)
    end
    return standing
end

local function held(handle)
    local contents = t.contents(handle)
    assert(contents ~= nil, "that is a vessel")
    return contents.water or 0
end

-- The last thing the mop said. `t.messages` DRAINS, so a spec asks
-- once and holds the answer.
local STROKE_SECONDS = 1.6

local function stroke_at(x, y)
    composition.click_deck(p, x, y)
    t.tick()
    t.run_seconds(STROKE_SECONDS)
end

local function said()
    local lines = t.messages(p)
    return lines[#lines] or ""
end

local water_at_the_start = t.matter_totals().substances.water

assert(math.abs(puddle() - 3.0) < 0.01, ("three liters on the deck, got %g"):format(puddle()))
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "mop"))) -- pick it up
t.tick()
assert(held(mop) == 0, "and a dry mop in hand")

-- ---------------------------------------------------------------
-- ONE STROKE, and the puddle is a head lighter. The engine trims the
-- transfer against what is there and what fits, so the deck keeps the
-- rest: a mop is not a drain.
-- ---------------------------------------------------------------
stroke_at(2, 1)
local stroke = said()
assert(stroke == "You run the mop over the deck.", "the stroke is reported: " .. stroke)
assert(3.0 - puddle() >= HEAD_L - 0.01, ("the puddle is at least a head lighter, got %g L"):format(puddle()))
local in_the_head = held(mop)
assert(
    in_the_head > 13.0 and in_the_head < 14.5,
    ("and the head is holding it: %g mol"):format(in_the_head)
)
assert(assert(t.vessel(mop)).headspace_l < 0.01, "with no room left in it")

-- ---------------------------------------------------------------
-- A SECOND STROKE with a full head moves nothing at all, and says so
-- rather than silently doing nothing.
-- ---------------------------------------------------------------
stroke_at(2, 1)
local refusal = said()
assert(refusal == "The mop is soaked through.", "a full mop refuses: " .. refusal)
assert(held(mop) <= in_the_head, "and takes on nothing")

-- ---------------------------------------------------------------
-- WRINGING IT OUT into the beaker beside you. A wring is not a
-- measured pour: what comes out is the head.
-- ---------------------------------------------------------------
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "beaker_bluespace")))
t.tick()
local wring = said()
assert(wring == "You wring the mop out.", "the wring is reported: " .. wring)
assert(held(mop) < 1e-4, ("the head is empty, got %g mol"):format(held(mop)))
assert(
    math.abs(held(beaker) - in_the_head) < 0.01,
    ("and the beaker has all of it: %g mol"):format(held(beaker))
)

-- And an empty mop has nothing to wring, in the words every empty
-- vessel uses.
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "beaker_bluespace")))
t.tick()
local spent = said()
assert(spent == "The mop is empty.", "a dry mop refuses: " .. spent)


-- ---------------------------------------------------------------
-- AND AGAIN: a wrung-out mop takes another head off the same puddle,
-- which is what makes a flood a chore rather than one click.
-- ---------------------------------------------------------------
stroke_at(2, 1)
assert(held(mop) > 13, "a wrung mop takes another head")

-- ---------------------------------------------------------------
-- WALKING OFF spends the stroke, and a click on a busy mop is not a
-- second stroke: tg's one clean at a time (cleaner.dm:96).
-- ---------------------------------------------------------------
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "beaker_bluespace")))
t.tick()
composition.click_deck(p, 2, 1)
t.tick()
t.move(p, "east")
t.run_seconds(STROKE_SECONDS)
assert(held(mop) < 1e-4, "a stroke walked away from lifts nothing")
t.move(p, "west")
t.run_seconds(0.5)
t.messages(p)

composition.click_deck(p, 2, 1)
t.tick()
composition.click_deck(p, 2, 1)
t.tick()
t.run_seconds(STROKE_SECONDS * 2)
local strokes = 0
for _, spoken in ipairs(t.messages(p)) do
    if spoken == "You run the mop over the deck." then
        strokes += 1
    end
end
assert(strokes == 1, ("two clicks, one stroke: %d"):format(strokes))

-- ---------------------------------------------------------------
-- NOTHING WAS MADE OR LOST doing any of it. The water is in three
-- places now instead of one -- the deck, the head, the beaker, plus
-- whatever went into the air over it -- and it is the same water.
-- ---------------------------------------------------------------
local water_at_the_end = t.matter_totals().substances.water
assert(
    math.abs(water_at_the_end - water_at_the_start) < 1e-6,
    ("the station is holding what it started with: %.6f -> %.6f"):format(
        water_at_the_start,
        water_at_the_end
    )
)
