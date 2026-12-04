local clock = require("@helpers/clock")
local atmos_cell = require("@helpers/atmos_cell")
local power = require("@helpers/power")

-- A flooded alcove fixture: two deep tiles held behind powered doors.
--
-- A map paints a tile with a Matter Blend and the tile opens the shift
-- holding it (docs/map-properties/blends.md). Nothing says a blend has
-- to be a gas, so this one is water: a liter of it thinning back into
-- the alcove and fifty liters standing at the airlock door.
--
-- What a crewman can actually tell is the LOOK at the deck, which is
-- the only place the ladder of puddle pictures is player-visible: a
-- bare tile with a puddle on it says so and names the amount, and a dry
-- tile beside it says nothing (sim/examine.rs, gated at the same
-- threshold the floor layer draws at, so a look never reports a film
-- the eye cannot find).
--
-- The rungs above this one -- the two river tiles a deep pool wears --
-- are proven where they live, by the asset gate walking every sprite a
-- profile names (content/matter_appearances.luau, tools/check.sh
-- lint-assets).

t.world_file("flooded_alcove.ron", 7)
-- The map asks for weight; the sunless sky that once gave it is weightless
-- now, so the alcove keeps that sky's cold and dark by hand.
t.set_environment({ sink_k = 2.7, insolation = 0 })
local p = t.join()
t.tick()
local spawn_x, spawn_y = t.pos(p)
assert(spawn_x == 11 and spawn_y == 3, "the crew starts at the corridor head")

local DEEP = { 11, 8 }
local SHALLOW = { 13, 7 }
local DRY = { 14, 7 }

local function look_at(xy)
    local floor = assert(t.component_instance(xy[1], xy[2], "floor_tiles"))
    local seen = t.examine_component(p, xy[1], xy[2], floor)
    assert(seen ~= nil, ("(%d,%d) is not in sight"):format(xy[1], xy[2]))
    return table.concat(seen.lines, "\n")
end

-- ---------------------------------------------------------------
-- Fifty liters at the door, and a liter three tiles back. The line
-- names the phase, because a puddle and a lump of ice on the same
-- deck are two different things to step in -- and it leads with the
-- volume, because a depth is what a crewman is deciding about.
-- ---------------------------------------------------------------
assert(
    look_at(DEEP) == "Standard station tiling, laid over the deck plating.\nA puddle: 50.00 L · 2775.50 mol of liquid water.",
    "the deep end reads as fifty liters: " .. look_at(DEEP)
)
assert(
    look_at(SHALLOW) == "Standard station tiling, laid over the deck plating.\nA puddle: 1.00 L · 55.51 mol of liquid water.",
    "and the shallow end as one: " .. look_at(SHALLOW)
)

-- ---------------------------------------------------------------
-- The dry tile beside it says nothing at all. The threshold is the
-- picture's own, so there is no such thing as a puddle a look
-- reports and the deck does not draw.
-- ---------------------------------------------------------------
assert(
    look_at(DRY) == "Standard station tiling, laid over the deck plating.",
    "a dry deck names its authored floor but has no puddle: " .. look_at(DRY)
)

-- ---------------------------------------------------------------
-- And the water is REAL, not a decal: fifty liters out of a 3 m3 cell
-- is 1.7% of the volume the air has (5% at 1 m3), so the air over the deep
-- end reads about 1.7 kPa higher than over a dry one -- a third of the
-- 1 m3 rise, so the floor is 1.0 / CELL_VOLUME_M3 kPa. A picture would not
-- do that.
-- ---------------------------------------------------------------
local deep_kpa = assert(t.room_pressure(DEEP[1], DEEP[2]))
local dry_kpa = assert(t.room_pressure(DRY[1], DRY[2]))
assert(
    deep_kpa > dry_kpa + 1.0 / atmos_cell.CELL_VOLUME_M3,
    ("the slug displaces the air over it: %.2f vs %.2f"):format(deep_kpa, dry_kpa)
)

-- ---------------------------------------------------------------
-- THE SILL IS WHAT HOLDS IT.
--
-- A liquid levels now (docs/matter-world/flow.md): five centimeters of
-- standing water is fifteen times the film water stops thinning at, so
-- the only reason this pool is still a pool half a minute into the
-- shift is that it has nowhere to go. The deep pair is a compartment --
-- walls at (12,7) and (13,8), the glazed leaf at (11,7) above it, the
-- exterior airlock at (11,9) below it -- and both leaves are shut. A
-- closed door seals its cell's links exactly as the wall beside it
-- does, for water as for air.
--
-- The liter tiles in the alcove need no sill: a liter over a square
-- meter is a millimeter deep, under the film, and a puddle under the
-- film has no excess for a link to take.
-- ---------------------------------------------------------------
t.run_seconds(30)
local still = look_at(DEEP)
local liters = tonumber(string.match(still, "A puddle: ([%d%.]+) L"))
assert(liters ~= nil, "the pool is still a pool: " .. still)
assert(liters > 50.0 * 0.99, "and still fifty liters of one: " .. still)
assert(
    look_at(DRY) == "Standard station tiling, laid over the deck plating.",
    "and it never reached the tile beside it"
)

-- ---------------------------------------------------------------
-- OPEN THE LEAF AND IT IS EVERYBODY'S PROBLEM.
--
-- Somebody walks down to the alcove and opens the glazed sill. The
-- breaker goes the moment the leaf is clear, because an unpowered door
-- has no motors to close itself with (tests/crowbar_test.luau) -- what
-- is being watched is water through a doorway, not the autoclose
-- timer.
--
-- A hundred liters then finds every tile of the corridor it can reach.
-- The claim is the COLLAPSE of the picture the shift opened with: a
-- fifty-to-one difference between the deep end and the alcove becomes a
-- difference of a few percent, and the tile that was dry is standing in
-- water deeper than the film.
-- ---------------------------------------------------------------
local function standing(xy)
    local liquid = t.room_liquid(xy[1], xy[2])
    return (liquid and liquid.water) or 0
end

local DEEP_TOO = { 12, 8 }
local FILM_L = 3.32 -- water on painted deck: 2*sqrt(sigma/rho g)*sin(theta/2)
local WATER_START = t.matter_totals().substances.water

local DEEP_START = standing(DEEP)
local before = DEEP_START / standing(SHALLOW)
assert(before > 45.0, ("the alcove opens fifty to one: %.1f"):format(before))

for _ = 1, 3 do
    t.move(p, "south")
    t.run_ticks(6)
end
local x, y = t.pos(p)
assert(x == 11 and y == 6, ("at the sill, got (%d,%d)"):format(x, y))
t.click(p, 11, 7, assert(t.target_at(p, 11, 7)))
t.run_ticks(clock.deadline_ticks(0.6) + 3) -- tg's 0.6 s swing, plus observation
assert(assert(t.door_at(11, 7)).open, "the glazed sill is open")
power.cut({ { 9, 3 } }, { { 10, 3 } })
assert(assert(t.door_at(11, 7)).open, "and a dead leaf stays where it was left")

t.run_seconds(500)

-- The pair let go of most of what it was holding -- a fraction of what
-- was painted there, not a depth: where the frontier stops is the
-- quantum's business and a number off this map would be pinning it.
-- And the two tiles of the pair are still level with each other.
assert(
    standing(DEEP) < 0.15 * DEEP_START,
    ("the deep end let go: %.4f L of %.4f"):format(standing(DEEP), DEEP_START)
)
assert(
    math.abs(standing(DEEP) - standing(DEEP_TOO)) <= 0.05 * standing(DEEP),
    ("the pair is level: %.4f and %.4f L"):format(standing(DEEP), standing(DEEP_TOO))
)

-- And the alcove came up to meet it. Not to the same number: each link
-- stops when its flux falls under the milliliter quantum, and a chain
-- of two dozen of them leaves a shallow gradient behind
-- (docs/matter-world/flow.md, "The residual"). Fifty to one is what
-- collapsed.
local after = standing(DEEP) / standing(SHALLOW)
assert(after < 1.2, ("the alcove came level with the door: %.3f"):format(after))
assert(standing(SHALLOW) > 4.0, ("the shallow end is deep now: %.4f L"):format(standing(SHALLOW)))
assert(standing(DRY) > FILM_L, ("and the dry tile is standing water: %.4f L"):format(standing(DRY)))

-- Every mole of it is the same water. A flood that conserves nothing
-- is a decal with extra steps.
assert(
    math.abs(t.matter_totals().substances.water - WATER_START) < 1e-6,
    ("the flood made and lost nothing: %.6f vs %.6f mol"):format(
        t.matter_totals().substances.water,
        WATER_START
    )
)
