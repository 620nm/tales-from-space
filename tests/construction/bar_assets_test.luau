local clock = require("@helpers/clock")

-- Verifies the imported floor, carpet, table, and seating prototypes:
-- wood_floor joins walls and wood_floor while drawing trim against other floors,
-- carpets and felt_table stay inside their own smooth groups, diner_booth
-- joins linearly across matching facings, and every new seat buckles/unbuckles.
t.world(
    [==[(
    name: "bar assets",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'w': (composition: (components: [(component: "station_base"), (component: "wood_floor")])),
        'r': (composition: (components: [(component: "station_base"), (component: "carpet_red")])),
        'g': (composition: (components: [(component: "station_base"), (component: "carpet_green")])),
    },
    levels: [
        (
            rows: [
                "##########",
                "#ww.rrg..#",
                "#.r......#",
                "#........#",
                "#........#",
                "#........#",
                "##########",
            ],
            structures: [
                (2, 3, "player_spawn", { "jobs": "medic" }),
                (3, 3, "player_spawn", { "jobs": "assistant" }),
                (4, 2, "wood_table"),
                (5, 2, "felt_table"),
                (6, 2, "felt_table"),
                (3, 4, "stool"),
                (4, 4, "bar_stool"),
                (1, 5, "diner_booth", { "dir": "south" }),
                (2, 5, "diner_booth", { "dir": "south" }),
                (3, 5, "diner_booth", { "dir": "south" }),
                (5, 5, "diner_booth", { "dir": "north" }),
                (6, 5, "diner_booth", { "dir": "north" }),
                (7, 5, "diner_booth", { "dir": "north" }),
            ],
            items: [
                (5, 3, "wrench"),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
    ],
)]==],
    7
)

local medic = t.join("medic")
local rider = t.join("assistant")
t.run_ticks(3)

local function has_comp_sprite(x: number, y: number, expected: string): boolean
    for _, row in t.seen_composition(medic, x, y) do
        if row.kind == "component" and row.sprite == expected then
            return true
        end
    end
    return false
end

local function comp_sprites(x: number, y: number): string
    local names: { string } = {}
    for _, row in t.seen_composition(medic, x, y) do
        if row.kind == "component" then
            names[#names + 1] = row.sprite
        end
    end
    return table.concat(names, ", ")
end

-- ---- wood_floor auto-boundary: joins wall (N, NW) and wood_floor (W), trims floor_tiles (E) and carpet_red (S) ----
assert(
    has_comp_sprite(2, 1, "wood_floor-137"),
    "expected wood_floor-137 (NORTH|WEST|NORTHWEST) at (2,1), got: " .. comp_sprites(2, 1)
)

-- ---- carpets smooth only with their own color ----
assert(has_comp_sprite(4, 1, "carpet_red-4"), "carpet_red-4 at (4,1): " .. comp_sprites(4, 1))
assert(has_comp_sprite(5, 1, "carpet_red-8"), "carpet_red-8 ignores carpet_green: " .. comp_sprites(5, 1))
assert(has_comp_sprite(6, 1, "carpet_green-0"), "carpet_green-0 ignores carpet_red: " .. comp_sprites(6, 1))

-- ---- felt_table smooths with felt_table, ignores wood_table, and holds placed items ----
assert(assert(t.structure_at(4, 2)).sprite == "wood_table-0", "wood_table ignores felt_table")
assert(assert(t.structure_at(5, 2)).sprite == "felt_table-4", "felt_table joins east felt_table only")
assert(assert(t.structure_at(6, 2)).sprite == "felt_table-8", "felt_table joins west felt_table only")

-- ---- diner_booth linear joining for south and north rows ----
assert(assert(t.structure_at(1, 5)).state == "join_right", "south row west end")
assert(assert(t.structure_at(2, 5)).state == "join_both", "south row middle")
assert(assert(t.structure_at(3, 5)).state == "join_left", "south row east end")
assert(assert(t.structure_at(5, 5)).state == "join_left", "north row west end")
assert(assert(t.structure_at(6, 5)).state == "join_both", "north row middle")
assert(assert(t.structure_at(7, 5)).state == "join_right", "north row east end")

-- ---- buckling and unbuckling across stool, bar_stool, and diner_booth ----
local BUCKLE_TICKS = clock.deadline_ticks(2.0) + 2

local function check_seat(sx: number, sy: number, proto: string, rx: number, ry: number): ()
    local seat = assert(t.target_at(medic, sx, sy, proto), "seat in view: " .. proto)
    t.pull(medic, rx, ry, t.body_target(medic, rider))
    t.run_ticks(2)
    t.pull(medic, sx, sy, seat)
    t.run_ticks(BUCKLE_TICKS)
    local bx, by = t.pos(rider)
    assert(bx == sx and by == sy, `{proto}: rider should sit at ({sx},{sy}), got ({bx},{by})`)
    -- Moving while fastened does not leave the seat.
    t.move(rider, "north")
    t.run_ticks(6)
    bx, by = t.pos(rider)
    assert(bx == sx and by == sy, `{proto}: rider stayed fastened`)
    -- Empty-hand primary click unbuckles.
    t.click(medic, sx, sy, seat)
    t.run_ticks(2)
    t.move(rider, "east")
    t.run_ticks(6)
    bx, by = t.pos(rider)
    assert(bx ~= sx or by ~= sy, `{proto}: rider can move after unbuckle`)
end

check_seat(3, 4, "stool", 3, 3)
-- Rider moved east to (4,4) on bar_stool tile, so step medic east toward it first.
t.move(medic, "east")
t.run_ticks(6)
-- Pull rider directly onto bar_stool (already on (4,4)).
local bar_stool = assert(t.target_at(medic, 4, 4, "bar_stool"), "bar_stool in view")
t.pull(medic, 4, 4, t.body_target(medic, rider))
t.run_ticks(2)
t.pull(medic, 4, 4, bar_stool)
t.run_ticks(2)
local bx, by = t.pos(rider)
assert(bx == 4 and by == 4, "rider seated on bar_stool")
t.move(rider, "north")
t.run_ticks(6)
bx, by = t.pos(rider)
assert(bx == 4 and by == 4, "rider stayed fastened on bar_stool")
t.click(medic, 4, 4, bar_stool)
t.run_ticks(2)

-- Step medic down to (3,4) beside booth (3,5) and rider at (4,4).
t.move(medic, "south")
t.run_ticks(6)
check_seat(3, 5, "diner_booth", 4, 4)

-- Place the wrench onto the felt_table surface at (5,2).
t.move(medic, "east")
t.run_ticks(6)
t.move(medic, "east")
t.run_ticks(6)
t.move(medic, "north")
t.run_ticks(6)
local wrench = assert(t.target_at(medic, 5, 3, "wrench"), "wrench in view")
t.click(medic, 5, 3, wrench)
t.run_ticks(2)
assert(t.hands(medic).held == "wrench", "medic picked up wrench")
local felt_table = assert(t.target_at(medic, 5, 2, "felt_table"), "felt_table in view")
t.click(medic, 5, 2, felt_table)
t.run_ticks(2)
assert(table.find(t.items_at(5, 2), "wrench") ~= nil, "wrench rests on felt_table surface")
