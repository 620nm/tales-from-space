local blood_books = require("@helpers/blood_books")
local ui_controls = require("@helpers/ui_controls")

-- The frag grenade: primed in the hand, five seconds, and then the blast
-- where it IS -- dropped, thrown or still held. Four grenades, one room,
-- each proving a different half: the first goes off in the hand that
-- primed it, the second on the deck under its armer, the third where a
-- throw put it, and the fourth past corner walls that cannot stop it.
--
-- Burn is the witness everywhere below. The direct blast is the only
-- thing on the station that deals it -- the volley flies impact, bleed
-- and organ rolls -- so a burn pool names its band no matter how the
-- fragments fell. The ring names it exactly, its 25 fitting every part;
-- the center names it exactly where the seam routes wide and as a floor
-- where a limb caps its 60 at 50. Brute is a floor throughout: the
-- blast's share plus the volley's.
t.world(
    [==[(
    name: "grenade range",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###########",
                "#.........#",
                "#........##",
                "#.......#.#",
                "#.........#",
                "#.........#",
                "#.........#",
                "###########",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [
                (1, 1, "frag_grenade"),
                (4, 2, "frag_grenade"),
                (3, 4, "frag_grenade"),
                (8, 2, "frag_grenade"),
            ],
        ),
    ],
    roof: [
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
    ],
)]==],
    2
)

local p0 = t.join()
local p1 = t.join()
local v1 = t.join()
local v2 = t.join()
local vl = t.join()
local p2 = t.join()
local v3 = t.join()
t.tick()

local function walk(p: number, moves: { string }): ()
    for _, dir in ipairs(moves) do
        if dir == "north" then
            t.move(p, "north")
        elseif dir == "south" then
            t.move(p, "south")
        elseif dir == "east" then
            t.move(p, "east")
        else
            t.move(p, "west")
        end
        t.run_ticks(6)
    end
end

local function burn(p: number): number
    return ui_controls.number(t.health(p).burn)
end

local function brute(p: number): number
    return ui_controls.number(t.health(p).brute)
end

local function has(list: { string }, want: string): boolean
    for _, got in ipairs(list) do
        if got == want then
            return true
        end
    end
    return false
end

local function said(p: number): string
    local lines = t.messages(p)
    return lines[#lines] or ""
end

local function destroyed_grenades(): { any }
    local out = {}
    for _, row in ipairs(t.ledger_rows("item_destroyed")) do
        if row.proto == "frag_grenade" then
            table.insert(out, row)
        end
    end
    return out
end

local function destroyed(): number
    return #destroyed_grenades()
end

local function shrapnel_launches(): { any }
    return t.ledger_rows("entity_launched")
end

local function shrapnel_settled_count(): number
    local count = 0
    for _, row in ipairs(t.ledger_rows("item_destroyed")) do
        if row.proto == "shrapnel" then
            count += 1
        end
    end
    return count
end

local function at(x: number, y: number): boolean
    return t.item_at(x, y, "frag_grenade") ~= nil
end

-- One blast's aftermath on the record: the discharge names the
-- reference params and the settle closes it, and the dirt lands in
-- two halves. The cloudy half grounds at detonate time over the blast
-- area's floor tiles -- kind 1, between the ash and the volley, the
-- ring dusted one each and seven heaped on the center, never past the
-- 3x3 and never on a wall. The shard half lands later where pellets
-- came down -- kind 0, after the settle, floor tiles only, none where
-- a pellet struck a body and none in the blast-by-default window.
local dirt_seen = 0
local blast_centers = { { 1, 5 }, { 4, 2 }, { 5, 5 }, { 8, 2 } }
local blast_floors = { 6, 9, 9, 7 }
local blast_shards = { 13, 4, 7, 4 }
local function is_wall(x: number, y: number): boolean
    if x <= 0 or x >= 10 or y <= 0 or y >= 7 then
        return true
    end
    return (x == 9 and y == 2) or (x == 8 and y == 3)
end
-- Mint ledger partitioned: the Nth detonation mints the Nth ash, and
-- every other mint is blood a wound spilled (`content/lib/bloodshed.luau`
-- answers every wounding receipt). Blood mints per blast are ballistics
-- — direct wounds plus pellet strikes — seed-pinned exactly like
-- `blast_shards` below. Blast 4 dropped from 13 to 12 when blasts moved
-- onto `sim.force.radial`: corner walls (9, 2) and (8, 3) now block
-- diagonal leakage, shielding `v3` at (9, 3) from the direct blast.
local blood_per_blast = { 3, 13, 9, 12 }
local function ash_mints(): { any }
    local ash = {}
    for _, row in ipairs(blood_books.minted()) do
        if row.substance == "ash" then
            table.insert(ash, row)
        else
            assert(row.substance == "blood", "a wound mints blood and nothing else mints")
            assert(
                ui_controls.number(row.moles) > 0,
                "a spilled wound names a positive amount"
            )
            assert(
                row.actor.kind == "script",
                ("blood mints attribute the file that asked, got %s"):format(
                    tostring(row.actor.kind)
                )
            )
        end
    end
    return ash
end
local function blood_mints(): number
    local blood = 0
    for _, row in ipairs(blood_books.minted()) do
        if row.substance == "blood" then
            blood += 1
        end
    end
    return blood
end
local function blast_dirt(n: number): ()
    local launches = shrapnel_launches()
    local start_idx = (n - 1) * 15 + 1
    local first_launch = assert(launches[start_idx], ("blast %d launches fifteen pellets"):format(n))
    assert(#launches == n * 15, ("blast %d launches %d total, got %d"):format(n, n * 15, #launches))
    assert(
        shrapnel_settled_count() == n * 15,
        ("blast %d settles %d pellets, got %d"):format(n, n * 15, shrapnel_settled_count())
    )
    for i = start_idx, n * 15 do
        local row = launches[i]
        assert(row.item == "shrapnel", ("blast %d launches shrapnel"):format(n))
        assert(row.range == 10, ("blast %d is thrown to ten tiles"):format(n))
        assert(row.bounces == 2, ("blast %d bounces twice"):format(n))
    end
    local ash = ash_mints()
    assert(#ash == n, ("blast %d mints the %dth ash, got %d"):format(n, n, #ash))
    local want_blood = 0
    for blast = 1, n do
        want_blood += blood_per_blast[blast]
    end
    local blood = blood_mints()
    assert(blood == want_blood, ("blast %d leaves %d blood mints, got %d"):format(n, want_blood, blood))
    local minted = ash[n]
    local dirt = t.ledger_rows("residue_settled")
    local center = blast_centers[n]
    local cloudy = 0
    local heaped = 0
    local shards = 0
    for index, row in ipairs(dirt) do
        if index > dirt_seen then
            local at = ui_controls.array(row.at)
            local ax, ay = ui_controls.number(at[1]), ui_controls.number(at[2])
            local share = ui_controls.number(row.fragments)
            if row.kind == 1 then
                assert(row.seq > minted.seq, "the fallout grounds after its ash")
                assert(row.seq < first_launch.seq, "and before its shrapnel launches")
                local reach = math.max(math.abs(ax - center[1]), math.abs(ay - center[2]))
                assert(reach <= 1, ("blast %d keeps its fallout in the 3x3, not (%d, %d)"):format(n, ax, ay))
                assert(not is_wall(ax, ay), ("blast %d grounds no wall (%d, %d)"):format(n, ax, ay))
                if share == 7 then
                    heaped += 1
                    assert(
                        ax == center[1] and ay == center[2],
                        ("blast %d heaps its center, not (%d, %d)"):format(n, ax, ay)
                    )
                else
                    assert(share == 1, "the ring dusts one each")
                end
                cloudy += 1
            else
                assert(row.kind == 0, "two kinds rest, no third")
                assert(row.seq > first_launch.seq, "shards land after launch")
                assert(not is_wall(ax, ay), ("no shard on a wall (%d, %d)"):format(ax, ay))
                shards += share
            end
        end
    end
    assert(cloudy == blast_floors[n], ("blast %d grounds %d floor tiles, got %d"):format(n, blast_floors[n], cloudy))
    assert(heaped == 1, ("blast %d heaps one center"):format(n))
    assert(shards == blast_shards[n], ("blast %d settles %d shards, got %d"):format(n, blast_shards[n], shards))
    dirt_seen = #dirt
end

-- ---------------------------------------------------------------
-- HELD: primed and never let go. A grenade in a hand carries no tile
-- of its own, so this is the nested-position edge: it bursts where
-- its armer stands.
-- ---------------------------------------------------------------
t.click(p0, 1, 1, assert(t.target_at(p0, 1, 1, "frag_grenade")))
t.tick()
assert(t.hands(p0).held == "frag_grenade", "the grenade is in hand")
assert(has(t.sounds(p0), "grenade_pickup"), "picked up on its own noise")

walk(p0, { "south", "south", "south", "south" })
local hx, hy = t.pos(p0)
assert(hx == 1 and hy == 5, "the holder stages alone")

t.use_self(p0)
t.tick()
assert(
    said(p0) == "You prime the frag grenade! Five seconds!",
    "priming is reported: " .. said(p0)
)
assert(has(t.sounds(p0), "grenade_arm"), "and clicked")

t.run_seconds(6)
assert(destroyed() == 1, "one fuse, one detonation")
local first_blast = assert(t.blast_result(), "frag grenade records an engine blast summary")
assert(first_blast.reason == "frag_grenade", "blast summary attributes frag_grenade")
assert(first_blast.tiles_reached > 0 and first_blast.body_hit_count >= 1, "first blast reaches holder")
assert(has(t.sounds(p0), "explosion"), "the room hears the blast")
assert(math.abs(burn(p0) - 20) < 0.01, ("the holder takes the center: %g burn"):format(burn(p0)))
assert(brute(p0) >= 40, ("and the center's brute: %g"):format(brute(p0)))
assert(burn(v1) == 0, "four tiles off, the spawn stack feels nothing")

-- THE ORDER: gone, ash, blast, dirt, launch, settle. The direct
-- blast's own hurt is the damage already on the record ahead of the
-- first shrapnel launch -- no strike can precede the launch that threw it --
-- and it lands between the ash and the launch on the detonation tick,
-- with the grounded dirt beside it (`blast_dirt` pins the dirt's own
-- rows between the same two).
local gone = destroyed_grenades()
local minted = blood_books.minted()
-- One detonation mints one ash; the holder's direct wound and the
-- pellets that struck them mint blood. The ash lands first: the deposit
-- runs inside the detonate, every wound's receipt after it.
assert(#gone == 1, "one detonation")
assert(minted[1].substance == "ash", "the ash lands first")
assert(gone[1].seq < minted[1].seq, "gone before the ash")
local first_launch = shrapnel_launches()[1]
assert(minted[1].seq < first_launch.seq, "ash before the shrapnel launches")
local direct = 0
for _, row in ipairs(t.ledger_rows("Damaged")) do
    if row.seq < first_launch.seq then
        direct += 1
        assert(row.tick == first_launch.tick, "the blast lands on the detonation tick")
        assert(minted[1].seq < row.seq, "after the ash")
    end
end
assert(direct > 0, "the direct blast is on the record")
blast_dirt(1)

-- ---------------------------------------------------------------
-- STATIONS: everyone walks out before the next three go off.
-- ---------------------------------------------------------------
walk(vl, { "east", "east", "east", "east", "south", "south", "south", "south", "south" })
walk(v1, { "east", "east", "east", "east", "south" })
walk(p1, { "east", "east", "east", "south" })
walk(p2, { "east", "east", "east", "east", "east", "east", "east", "south" })
walk(v2, {
    "east",
    "east",
    "east",
    "east",
    "east",
    "east",
    "south",
    "south",
    "south",
    "south",
    "south",
    "east",
})
walk(v3, {
    "east",
    "east",
    "east",
    "east",
    "east",
    "east",
    "south",
    "south",
    "south",
    "east",
    "east",
    "north",
})
local function placed(p: number, x: number, y: number, who: string): ()
    local px, py = t.pos(p)
    assert(px == x and py == y, ("%s stands at (%d, %d), got (%d, %d)"):format(who, x, y, px, py))
end
placed(vl, 5, 6, "the landing witness")
placed(v1, 5, 2, "the ring witness")
placed(p1, 4, 2, "the armer")
placed(p2, 8, 2, "the second armer")
placed(v2, 8, 6, "the far witness")
placed(v3, 9, 3, "the diagonal witness")

-- ---------------------------------------------------------------
-- DECK: armed, refused twice, dropped, and the fuse watched.
-- ---------------------------------------------------------------
t.click(p1, 4, 2, assert(t.target_at(p1, 4, 2, "frag_grenade")))
t.tick()
t.use_self(p1)
t.tick()
assert(
    said(p1) == "You prime the frag grenade! Five seconds!",
    "the second priming is reported too"
)
t.use_self(p1)
t.tick()
assert(
    said(p1) == "The frag grenade is already primed.",
    "a second pin-pull is refused: " .. said(p1)
)
t.drop(p1)
t.tick()
assert(has(t.sounds(p1), "grenade_drop"), "dropped on its own noise")
assert(
    (assert(t.item_at(4, 2, "frag_grenade"))).state == "armed",
    "lying armed where it was dropped"
)

t.run_seconds(2)
assert(at(4, 2), "two seconds in, the fuse is still burning")
t.run_seconds(2)
assert(at(4, 2), "and at four seconds it still is")
t.run_seconds(2)
assert(destroyed() == 2, "past five, it went off -- once")
assert(has(t.sounds(p1), "explosion"), "the armer hears it")

-- The bands: the center takes 40 brute and up to 20 burn (a limb can cap
-- the combined 60 at 50), the ring 15 and 10, and everyone past arm's length
-- takes no burn at all.
local p1_burn = burn(p1)
assert(p1_burn >= 10 and p1_burn <= 20, ("center burn: %g"):format(p1_burn))
assert(brute(p1) >= 40, ("center brute floor: %g"):format(brute(p1)))
assert(math.abs(burn(v1) - 10) < 0.01, ("ring burn: %g"):format(burn(v1)))
assert(brute(v1) >= 15, ("ring brute floor: %g"):format(brute(v1)))
assert(burn(v2) == 0, "past the blast, no burn")
assert(burn(vl) == 0, "four tiles off, no burn")
assert(burn(p2) == 0, "four tiles off, no burn")
assert(burn(v3) == 0, "five tiles off, no burn")
assert(math.abs(burn(p0) - 20) < 0.01, "and the first blast's victim is untouched")

-- Every blast launches fifteen shrapnel pellets and the tick settles them.
blast_dirt(2)

-- The deck blast's volley shredded its own armer: ten tiles of
-- fragments cut everyone standing, and the throw below needs hands,
-- not history. The armer's brute is set back to zero -- the burn pool
-- keeps its twenty, and the next half proves its own.
t.set_health(p1, { brute = 0 })

-- ---------------------------------------------------------------
-- THROWN: primed, then thrown. The fuse outlives the flight and the
-- blast goes off where the grenade came to rest, not where it left.
-- ---------------------------------------------------------------
walk(p1, { "south" })
t.click(p1, 3, 4, assert(t.target_at(p1, 3, 4, "frag_grenade")))
t.tick()
assert(t.hands(p1).held == "frag_grenade", "the second grenade is in hand")
t.use_self(p1)
t.tick()
walk(p1, { "north" })
t.throw(p1, 5, 5)
t.tick()
assert(t.hands(p1).held == nil, "it left the hand primed")
t.run_ticks(10)
assert(at(5, 5), "and came to rest on the landing tile")
assert(
    (assert(t.item_at(5, 5, "frag_grenade"))).state == "armed",
    "still armed after the flight"
)
assert(has(t.sounds(p1), "grenade_drop"), "landing on the drop sound, tg's chain")

-- Onto the landing tile while the fuse still burns: bodies keep out
-- of the flight path, not out of the blast.
walk(vl, { "north" })
placed(vl, 5, 5, "the landing witness")

t.run_seconds(6)
assert(destroyed() == 3, "the thrown grenade went off")
-- Floors, not exact: the seam routes zone-less blows and caps them at
-- the part's max, so a center blow caught by a limb lands short. The
-- ring below is exact because 25 fits every part; the center exactness
-- is proven by the two deck blasts above.
assert(burn(vl) >= 10, ("the landing tile is the center: %g burn"):format(burn(vl)))
assert(brute(vl) >= 40, "with the center's brute")
assert(math.abs(burn(p1) - p1_burn) < 0.01, "three tiles back, the thrower is untouched")
blast_dirt(3)

-- ---------------------------------------------------------------
-- DIAGONAL: both orthogonal corners are wall, so the engine blast wave
-- blocks diagonal corner-cutting (`propagation.rs`) and shields `v3`
-- behind (9, 2) and (8, 3) from the direct blast.
-- ---------------------------------------------------------------
-- Three volleys have cut the second armer standing idle; the priming
-- below needs hands, so the brute is set back to zero like the first
-- armer's was. The burn pool is still empty and stays the proof.
t.set_health(p2, { brute = 0 })
t.click(p2, 8, 2, assert(t.target_at(p2, 8, 2, "frag_grenade")))
t.tick()
t.use_self(p2)
t.tick()
t.drop(p2)
t.tick()
t.run_seconds(6)
assert(destroyed() == 4, "the fourth grenade went off")
local fourth_blast = assert(t.blast_result(), "fourth frag grenade records a blast summary")
assert(fourth_blast.reason == "frag_grenade", "fourth blast attributes frag_grenade")
assert(math.abs(burn(p2) - 20) < 0.01, "its armer takes the center")
assert(burn(v3) == 0, ("corner walls shield the diagonal witness: %g"):format(burn(v3)))
assert(burn(v2) == 0, "four tiles down, still no burn")
blast_dirt(4)
