-- A puddle levels, and a shut door is a sill.
--
-- Water on a deck spreads by gravity at a rate viscosity sets, and
-- stops when every tile it can reach stands at the same depth
-- (docs/matter-world/flow.md). What it CANNOT cross is a sealed link,
-- and a closed airlock is one: the leaf holds a flood the way the wall
-- beside it does, until somebody opens it and the same water goes
-- through. The third claim is the floor under all of it -- surface
-- tension leaves a film about 3.3 mm of water deep, so a spill thinner
-- than that has no excess to give and stays exactly where it landed.
--
-- The corridor is five tiles with an airlock on the fourth. Nothing
-- here is powered, which is the point twice over: a dark leaf is shut
-- to begin with, and once pried it has no motors to close itself again
-- (tests/crowbar_test.luau), so the flood is watched rather than the
-- autoclose timer.

local FILM_L = 3.32 -- 2*sqrt(sigma/rho g)*sin(theta/2), water on painted deck

-- 60 L of water, which is 3330.6 mol: 55.51 mol is a liter of it, and
-- sixty of those over a square meter of deck is six centimeters deep --
-- eighteen films, so there is excess to move for as long as it takes to
-- level five tiles. The two air rows ride along because a `total` blend
-- IS the tile's whole contents: water on its own would open the
-- corridor airless. They are ordinary 21/79 at 20 C over a cubic meter
-- (41.573 mol = 101.325 kPa), the arithmetic
-- content/blends/breathable_air.luau spells out.
local CORRIDOR = [==[(
    name: "spill corridor",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '+': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Door)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#...+.#",
                "#######",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(2, 1, "crowbar")],
            painted: [(1, 1, "spill_60l")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
    blends: {
        "spill_60l": (rows: [("water", 3330.6), ("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: total),
    },
)]==]

t.world(CORRIDOR, 0)

local p = t.join()
t.tick()

local function liters(x)
    local standing = t.room_liquid(x, 1)
    return (standing and standing.water) or 0
end

local function dry(x, why)
    local standing = t.room_liquid(x, 1)
    local held = (standing and standing.water) or 0
    assert(held < 1e-6, ("%s: (%d,1) holds %g L"):format(why, x, held))
end

-- Equal to within five percent of the deeper of the two. The spec
-- never names the depth: what the law promises is a level, and the
-- level a corridor settles at is arithmetic on what was poured.
local function level(a, b, why)
    local ha, hb = liters(a), liters(b)
    local deeper = math.max(ha, hb)
    assert(deeper > 1.0, ("%s: (%d,1) and (%d,1) are both dry"):format(why, a, b))
    assert(
        math.abs(ha - hb) <= 0.05 * deeper,
        ("%s: (%d,1) reads %.4f L and (%d,1) reads %.4f L"):format(why, a, ha, b, hb)
    )
end

local function water_everywhere()
    return t.matter_totals().substances.water
end

local POURED = water_everywhere()
assert(math.abs(POURED - 3330.6) < 1e-6, ("the blend is what was painted: %.4f mol"):format(POURED))
assert(liters(1) > 59.9, ("and it is standing on one tile: %.4f L"):format(liters(1)))

-- ---------------------------------------------------------------
-- IT SPREADS FROM WHERE IT FELL.
--
-- One second in, the tile it landed on is still the deepest, the
-- one beside it is shallower, and the third has not been reached.
-- A puddle crosses tiles; it does not appear in a room.
-- ---------------------------------------------------------------
t.run_seconds(1)
assert(liters(1) > liters(2), ("the source is deeper: %.4f vs %.4f"):format(liters(1), liters(2)))
assert(
    liters(2) > liters(3),
    ("and the frontier shallower still: %.4f vs %.4f"):format(liters(2), liters(3))
)
dry(4, "the shut leaf has not been crossed")

-- ---------------------------------------------------------------
-- AND THEN IT IS LEVEL, AND THE DOOR IS A WALL.
--
-- Three tiles, one depth, in five seconds. The fourth tile is the
-- one under the leaf -- its own sealed pocket while the door is shut,
-- exactly as a gas cannot reach it (tests/diffusion_test.luau) -- and
-- the fifth is behind it.
-- ---------------------------------------------------------------
t.run_seconds(4)
level(1, 2, "the corridor leveled")
level(2, 3, "the corridor leveled")
assert(liters(1) > 3.0 * FILM_L, ("and it is deep water: %.4f L"):format(liters(1)))
dry(4, "a shut door is a sill")
dry(5, "and nothing got past it")

-- Every mole is still on the books. Some of the puddle is vapor by
-- now -- a wet deck dries into the room over it (tests/spill_test.luau)
-- -- so the reading that has to hold is the whole of the water, not the
-- part of it that is still liquid.
assert(
    math.abs(water_everywhere() - POURED) < 1e-6,
    ("nothing was made or lost: %.6f vs %.6f mol"):format(water_everywhere(), POURED)
)
assert(liters(1) + liters(2) + liters(3) < 60.1, "and no tile invented any")

-- ---------------------------------------------------------------
-- OPEN IT, AND THE SAME WATER GOES THROUGH.
--
-- A crowbar on a dark leaf: seconds of prying, and then it stays
-- open. Ten seconds later the flood has found the two tiles it
-- could not reach and all five stand at one depth -- twelve liters
-- apiece, because sixty liters over five tiles is what leveling MEANS.
-- ---------------------------------------------------------------
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "crowbar")))
t.tick()
assert(t.hands(p).held == "crowbar", "the crowbar is in hand")
t.move(p, "east")
t.run_ticks(4)
t.move(p, "east")
t.run_ticks(4)
assert(not assert(t.door_at(4, 1)).powered, "the leaf is dark, so it will not shut itself again")
t.click(p, 4, 1, assert(t.target_at(p, 4, 1)))
t.run_seconds(4)
assert(assert(t.door_at(4, 1)).open, "pried open")

t.run_seconds(10)
level(1, 2, "the whole corridor leveled")
level(2, 3, "the whole corridor leveled")
level(3, 4, "the whole corridor leveled")
level(4, 5, "the whole corridor leveled")
assert(liters(5) > FILM_L, ("the far end is a puddle, not a film: %.4f L"):format(liters(5)))
assert(
    math.abs(water_everywhere() - POURED) < 1e-6,
    ("and still every mole: %.6f vs %.6f mol"):format(water_everywhere(), POURED)
)

-- ---------------------------------------------------------------
-- UNDER THE FILM THERE IS NO EXCESS.
--
-- The other end of the same law. Three liters over a square meter of
-- deck is 3.0 mm, and water on painted steel stops thinning at 3.3 mm,
-- so a puddle that size is ALREADY the film: it has no excess, no link
-- can take any of it, and two hundred ticks later it is exactly where
-- it was painted while the corridor beside it stays dry. The flood
-- above moved a tile in twenty.
--
-- The beaker tipped beside it is the same claim in a player's hands.
-- 0.60 mol of water is 10.8 mL -- a hundredth of a millimeter, three
-- hundred films thinner -- and what takes it off the deck is not a
-- neighboring tile but the air over it (tests/spill_test.luau).
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "under the film",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#######",
            ],
            structures: [(3, 1, "player_spawn")],
            items: [(3, 1, "beaker.water")],
            painted: [(1, 1, "film_3l")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
    blends: {
        "film_3l": (rows: [("water", 166.53), ("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: total),
    },
)]==],
    0
)

local q = t.join()
t.tick()

local beaker = assert(t.target_at(q, 3, 1, "beaker.water"))
t.click(q, 3, 1, beaker) -- pick it up
t.tick()
t.click_tile(q, 4, 1) -- and tip it onto the deck beside us
t.tick()

local painted = liters(1)
assert(
    painted > 2.95 and painted < FILM_L,
    ("three liters is under the film: %.4f L"):format(painted)
)
local tipped = liters(4)
assert(tipped > 0.010 and tipped < 0.011, ("and 10.8 mL is on the deck: %.6f L"):format(tipped))

local WATER_START = water_everywhere()
t.run_seconds(10)

assert(liters(1) > 2.9, ("the film stayed where it was painted: %.4f L"):format(liters(1)))
dry(2, "and its neighbor was never wet")
dry(3, "nor the tile past that")
dry(5, "nor the far side of the tipped beaker")
assert(
    math.abs(water_everywhere() - WATER_START) < 1e-6,
    ("every mole accounted for: %.6f vs %.6f"):format(water_everywhere(), WATER_START)
)

-- What left the deck went up, not sideways: the air over the tile the
-- beaker was tipped onto is carrying it.
local vapor = assert(t.room_gas(4, 1)).water
assert(vapor ~= nil and vapor > 1e-3, "the tipped beaker dried into the room")
