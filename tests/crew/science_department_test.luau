-- Science department roles, access permissions, kits and spawn markers:
-- `research_director` (cap 1) grants both `station.science` and
-- `station.research_director`, `scientist` grants `station.science` only,
-- `station.captain` masks both, `engineer` is refused at science doors, and
-- maps without science spawn markers still boot and seat both roles cleanly.
local access_bench = require("@helpers/access_bench")

type Dict = { [string]: unknown }

local function word(access: string): string
    return '{ "access": "' .. access .. '" }'
end

local function as_dict(value: unknown): Dict?
    return if type(value) == "table" then value :: Dict else nil
end

local function note_key(player: number): string?
    local state = as_dict(t.ui(player, "crew"))
    local view = if state ~= nil then as_dict(state.data) else nil
    local note = if view ~= nil then as_dict(view.note) else nil
    local keyed = if note ~= nil then as_dict(note.keyed) else nil
    local ref = if keyed ~= nil then as_dict(keyed.reference) else nil
    local pack = if ref ~= nil then ref.pack else nil
    return if type(pack) == "string" then pack else nil
end

local function has_item(items: { string }, wanted: string): boolean
    for _, item in items do
        if item == wanted then
            return true
        end
    end
    return false
end

local function step(player: number, dir: "north" | "south" | "east" | "west"): ()
    t.move(player, dir)
    t.run_ticks(8)
end

-- ---- Research Director opens both station.science and station.research_director.
access_bench.world(
    "research director access",
    access_bench.spawn("research_director", 3)
        .. ", "
        .. access_bench.leaf(5, "airlock", word("station.science"))
        .. ", "
        .. access_bench.leaf(7, "airlock", word("station.research_director")),
    ""
)
local rd = t.join("research_director")
t.run_seconds(1.0)
local rd_worn = t.worn(rd)
assert(rd_worn.uniform == "uniform_research_director", "RD wears the RD uniform")
assert(rd_worn.suit == "labcoat_research_director", "RD wears the RD labcoat")
assert(rd_worn.id == "id_research_director", "RD wears the RD ID card")
assert(rd_worn.mask == "breath_mask", "RD wears the breath mask")
assert(rd_worn.back == "backpack", "RD wears the backpack")
local rd_pack = t.stored(rd, "back")
assert(has_item(rd_pack, "emergency_tank.oxygen"), "RD pack holds emergency oxygen")
assert(has_item(rd_pack, "headset"), "RD pack holds a headset")
access_bench.bump(rd, 5)
assert(assert(t.door_at(5, 1)).open, "RD opens a station.science door")
access_bench.pass_through(rd, 5)
access_bench.bump(rd, 7)
assert(assert(t.door_at(7, 1)).open, "RD opens a station.research_director door")

-- ---- Captain mask includes both science and research_director permissions.
access_bench.world(
    "captain science access",
    access_bench.spawn("captain", 3)
        .. ", "
        .. access_bench.leaf(5, "airlock", word("station.science"))
        .. ", "
        .. access_bench.leaf(7, "airlock", word("station.research_director")),
    ""
)
local captain = t.join("captain")
t.run_seconds(1.0)
access_bench.bump(captain, 5)
assert(assert(t.door_at(5, 1)).open, "captain mask opens a station.science door")
access_bench.pass_through(captain, 5)
access_bench.bump(captain, 7)
assert(assert(t.door_at(7, 1)).open, "captain mask opens a station.research_director door")

-- ---- Scientist opens station.science and is refused at station.research_director.
access_bench.world(
    "scientist access",
    access_bench.spawn("scientist", 3)
        .. ", "
        .. access_bench.leaf(5, "airlock", word("station.science"))
        .. ", "
        .. access_bench.leaf(7, "airlock", word("station.research_director")),
    ""
)
local scientist = t.join("scientist")
t.run_seconds(1.0)
local sci_worn = t.worn(scientist)
assert(sci_worn.uniform == "uniform_scientist", "scientist wears the scientist uniform")
assert(sci_worn.suit == "labcoat_scientist", "scientist wears the scientist labcoat")
assert(sci_worn.id == "id_scientist", "scientist wears the scientist ID card")
assert(sci_worn.mask == "breath_mask", "scientist wears the breath mask")
assert(sci_worn.back == "backpack", "scientist wears the backpack")
local sci_pack = t.stored(scientist, "back")
assert(has_item(sci_pack, "emergency_tank.oxygen"), "scientist pack holds emergency oxygen")
assert(has_item(sci_pack, "headset"), "scientist pack holds a headset")
access_bench.bump(scientist, 5)
assert(assert(t.door_at(5, 1)).open, "scientist opens a station.science door")
access_bench.pass_through(scientist, 5)
access_bench.bump(scientist, 7)
assert(
    not assert(t.door_at(7, 1)).open,
    "scientist is refused at a station.research_director door"
)

-- ---- Engineer is refused at a station.science door.
access_bench.world(
    "engineer refused at science",
    access_bench.spawn("engineer", 3)
        .. ", "
        .. access_bench.leaf(5, "airlock", word("station.science")),
    ""
)
local engineer = t.join("engineer")
t.run_seconds(1.0)
access_bench.bump(engineer, 5)
assert(not assert(t.door_at(5, 1)).open, "engineer is refused at a station.science door")

-- ---- A map without science spawn markers still boots cleanly, seats RD (cap 1)
-- through preparation and multiple scientists via the late-join crew screen.
local NO_SCIENCE_MARKERS = [==[(
    name: "no science markers",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: [
            "#######",
            "#.....#",
            "#.....#",
            "#######",
        ],
        structures: [
            (1, 1, "player_spawn", { "jobs": "engineer" }),
            (2, 1, "player_spawn", { "fallback": true }),
        ],
    )],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(NO_SCIENCE_MARKERS, 7, "space_station")
assert(#t.ledger_rows("lunatic/tfs:map_boot_failed") == 0, "map without science markers boots cleanly")
local rd_first = t.connect()
local rd_second = t.connect()
local sci_first = t.connect()
local sci_second = t.connect()
assert(t.prepare(rd_first, {
    name = "Ada Director",
    choices = { ranked = { "research_director" }, fallback = false },
}))
assert(t.ready(rd_first))
t.operator("start_now")
t.run_ticks(1)
assert(t.round_status().phase == "playing", "round starts with RD cohort")
assert(assert(t.body(rd_first), "RD is seated on the fallback marker").animate)
local rfx, rfy = t.pos(rd_first)
assert(rfx == 2 and rfy == 1, "RD lands on the fallback marker when no science marker exists")
assert(t.worn(rd_first).id == "id_research_director", "cohort RD arrives wearing the RD ID card")
step(rd_first, "south")
step(rd_first, "west")

-- Second RD claimant hits the cap of 1.
t.ui_press(rd_second, "job/research_director")
t.run_ticks(1)
assert(not pcall(t.body, rd_second), "second RD claimant stays bodiless at cap 1")
assert(note_key(rd_second) == "lunatic/tfs:ui.crew.full", "capped RD reports full")

-- Scientist is uncapped and lands on the fallback marker without science markers.
t.ui_press(sci_first, "job/scientist")
t.run_ticks(1)
assert(assert(t.body(sci_first), "first scientist boards via crew screen").animate)
assert(t.worn(sci_first).id == "id_scientist", "late-joined scientist wears the scientist ID card")
step(sci_first, "south")
step(sci_first, "east")

t.ui_press(sci_second, "job/scientist")
t.run_ticks(1)
assert(assert(t.body(sci_second), "second scientist boards because scientist is uncapped").animate)
assert(t.worn(sci_second).id == "id_scientist", "second scientist wears the scientist ID card")
assert(#t.script_errors() == 0, "no script errors on science department join flow")

-- ---- Science department category and exact job spawn markers.
local SCIENCE_MARKERS = [==[(
    name: "science markers",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: [
            "#######",
            "#.....#",
            "#######",
        ],
        structures: [
            (1, 1, "player_spawn", { "fallback": true }),
            (2, 1, "player_spawn", { "jobs": "science" }),
            (3, 1, "player_spawn", { "jobs": "research_director" }),
        ],
    )],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(SCIENCE_MARKERS, 0, "space_station")
local rd_marked = t.join("research_director")
local rdx, rdy = t.pos(rd_marked)
assert(rdx == 3 and rdy == 1, "RD prefers its exact marker over the science category marker")
local sci_marked = t.join("scientist")
local scx, scy = t.pos(sci_marked)
assert(scx == 2 and scy == 1, "scientist lands on the science category marker")
