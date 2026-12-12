-- Walk the shipped terrain sampler from its shore spawn. The sea and lake
-- fill their lower cells, the pier stays at shore level, the half-steps
-- rim a wading pool, and the cliff house's stairs lead to the plateau.
t.world_file("terrain_sampler.ron", 0, "free_build")
t.set_round_flag("lunatic/tfs:breathing", false)

local SAND = "#D9C48F"
local SOIL = "#5C4033"
local SILICA = "#C8C4BC" -- content/substances/ground/silica.luau
local FULL_CELL_L = 3000 -- content/lib/tile_geometry.luau
local WADE_SECONDS = 0.1 -- content/lib/wading.luau

local p = t.join()
t.run_ticks(4)

local function ground_face(x: number, y: number, level: number, tint: string): ()
    for _, face in t.seen_ground(p, x, y, level) do
        if not face.underlay then
            assert(face.look == "ground_shell" and face.tint == tint, `ground at ({x}, {y}, {level}) draws {tint}`)
            return
        end
    end
    error(`missing ground at ({x}, {y}, {level})`)
end

local function cover(x: number, y: number, look: string): ()
    for _, part in t.seen_matter(p, x, y) do
        if part.look == look and not part.underlay then
            return
        end
    end
    error(`missing {look} cover at ({x}, {y})`)
end

ground_face(36, 34, 0, SAND)
ground_face(33, 35, 0, SOIL)

local function water_liters(x: number, y: number, level: number): number
    local liquid = t.room_liquid(x, y, level)
    if liquid == nil then
        error(`expected a room at ({x}, {y}, {level})`)
    end
    return liquid.water or 0
end

local function assert_basin(x: number, y: number, name: string): ()
    local lower = water_liters(x, y, -1)
    local upper = water_liters(x, y, 0)
    assert(math.abs(lower - FULL_CELL_L) < 1, `the {name} fills level -1, got {lower} L`)
    assert(upper < 1, `level 0 above the {name} stays dry, got {upper} L`)
end

assert_basin(58, 10, "sea")
assert_basin(14, 12, "lake")

type Direction = "north" | "south" | "east" | "west"

local function step(direction: Direction, count: number?): ()
    for _ = 1, count or 1 do
        t.move(p, direction)
        t.run_seconds(0.5)
    end
end

local function at(x: number, y: number, why: string): ()
    local px, py = t.pos(p)
    assert(px == x and py == y, `{why}, expected ({x}, {y}), at ({px}, {py})`)
end

at(36, 35, "the body spawns on the shore")
step("south", 3)
at(36, 37, "the cliff at y = 38 stops a walk")
local face = t.seen_ground(p, 36, 38)
assert(#face == 1 and face[1].look == "cliff_shell", "and draws the step's cliff face")
assert(face[1].tint == SILICA, "in quartz's color, got " .. face[1].tint)

-- The refused walk became a climb: two seconds later the body is on top.
t.run_seconds(2.5)
at(36, 38, "the body climbs onto the cliff")
step("south", 2)
at(36, 40, "and walks along its top")
step("south")
at(36, 41, "and steps down off it onto the sand")

-- Back over the cliff, then along the catwalk to its far end over the sea.
step("north")
t.run_seconds(2.5)
at(36, 40, "the south face of the cliff can be climbed")
step("north", 9)
at(36, 31, "the pier is reachable from shore")
step("east", 22)
at(58, 31, "the body walks to the far end of the pier")
assert_basin(58, 31, "sea beneath the pier")
assert(#t.ledger_rows("level_changed") == 0, "the catwalk supports the body at shore level")
step("west", 22)
step("south", 4)
at(36, 35, "the body returns from the pier")

-- The round trip gives water time to spill onto the last sand tile.
local beach_water = water_liters(44, 35, 0)
assert(beach_water < 1, `the beach beside the sea stays dry, got {beach_water} L`)
assert_basin(45, 35, "sea beside the beach")

-- Measure the gap between consecutive westward steps on sand and in water.
local function walk_west_to(x: number): number
    for ticks = 1, t.tick_hz() do
        t.move(p, "west")
        t.tick()
        if t.pos(p) == x then
            return ticks
        end
    end
    error(`the body did not walk west to column {x}`)
end

walk_west_to(35)
local dry_ticks = walk_west_to(34)
walk_west_to(33)
t.run_seconds(0.5)
step("west")
at(33, 35, "the pool rim stops a walk")
t.run_seconds(2.5)
at(32, 35, "the body climbs onto the dry half-step rim")
assert(water_liters(32, 35, 0) < 1, "the rim holds the pool's water")
step("west")
at(31, 35, "the body steps into the pool")
local pool = water_liters(30, 35, 0)
assert(math.abs(pool - 500) < 1, `the pool is half a meter deep, got {pool} L`)
walk_west_to(30)
local wet_ticks = walk_west_to(29)
local cliff = t.seen_ground(p, 25, 38)[1]
assert(cliff and cliff.look == "cliff_shell" and cliff.tint == SILICA, "the silica steps draw a cliff")
local joins = assert(cliff.joins, "the cliff draws a shell")
assert(joins.w and joins.e and not joins.n, "the cliff joins silica at 24 and 26 and keeps its north edge")
local wade_ticks = math.floor(dry_ticks + WADE_SECONDS * t.tick_hz() + 0.5)
assert(wet_ticks == wade_ticks, `the pool slows walking to a wade, got {wet_ticks} ticks, expected {wade_ticks}`)
t.run_seconds(0.5)
step("east", 2)
step("east")
t.run_seconds(2.5)
at(32, 35, "the body climbs out onto the rim")
step("east")

-- Walk through the garage and up the real stair link onto the plateau.
step("north", 6)
step("west", 7)
cover(27, 29, "moss")
cover(24, 29, "grass")
step("west", 4)
at(22, 29, "the body reaches the front of the cliff house")
step("north")
at(22, 28, "the body enters the house through the garage")
step("west")
at(22, 28, "the solid rock beside the garage blocks the way")
step("north", 4)
at(22, 24, "the body steps onto the stair flight")
step("north")
at(22, 23, "the stairs reach the upper landing")
local changes = t.ledger_rows("level_changed")
assert(#changes == 1 and changes[1].via == "link", "only the stair flight changes levels")
local from, to = changes[1].pos, changes[1].to
assert(from and from[3] == 0 and type(to) == "table" and (to :: { number })[3] == 1, "the stairs go from 0 to +1")
step("north", 2)
at(22, 21, "the body steps through the upper door onto the plateau")
ground_face(22, 21, 1, SILICA)
