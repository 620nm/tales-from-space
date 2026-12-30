-- Engine radial blast wave integration: wall shielding and tg break tiers
-- (walls.dm:123-143), glass breaking before plain walls (with a live frag
-- grenade), and hull breach venting a pressurized room to vacuum.

local function has_component(x: number, y: number, id: string): boolean
    local comp = t.composition(x, y)
    for _, row in comp.components do
        if row.component == id then
            return true
        end
    end
    return false
end

local function hit_at(res: SpecBlastResult, x: number, y: number): boolean
    for _, hit in res.hits do
        if hit.x == x and hit.y == y then
            return true
        end
    end
    return false
end

local function walk(p: number, moves: { "north" | "south" | "east" | "west" }): ()
    for _, dir in moves do
        t.move(p, dir)
        t.run_ticks(6)
    end
end

-- ---------------------------------------------------------------------------
-- 1. WALL SHIELDING, GIRDER DISMANTLE, OBLITERATION, AND REINFORCED WALL TIER
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "blast wall tiers",
    environment: (kind: Exact(space), gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
        'R': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "reinforced_wall")])),
    },
    levels: [
        (
            rows: [
                "RRRRRRRRR",
                "R..#....R",
                "RRRRRRRRR",
                "R..#....R",
                "RRRRRRRRR",
                "R..R....R",
                "RRRRRRRRR",
                "R..R....R",
                "RRRRRRRRR",
            ],
            structures: [(4, 1, "player_spawn")],
            items: [(4, 5, "crowbar"), (4, 7, "crowbar")],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==],
    0
)
t.set_round_flag("lunatic/tfs:breathing", false)
local p = t.join()
t.tick()
local px, py = t.pos(p)
assert(px == 4 and py == 1, "witness stands behind plain wall at (4, 1)")

-- Lane 1 (y = 1): weak blast absorbed by plain wall; body behind it is shielded.
local shielded = t.fire_blast({
    x = 2,
    y = 1,
    radius = 3,
    strength = 25,
    falloff = 10,
    cause = "wall_shield",
})
assert(has_component(3, 1, "wall"), "weak blast leaves plain wall intact")
assert(not hit_at(shielded, 4, 1), "intact plain wall shields body behind it")

-- Lane 1 (y = 1): middle-ring blast breaks plain wall into a girder and
-- reaches the body behind it with attenuated strength.
local dismantled = t.fire_blast({
    x = 2,
    y = 1,
    radius = 4,
    strength = 55,
    falloff = 10,
    cause = "wall_dismantle",
})
assert(not has_component(3, 1, "wall"), "middle-ring blast removes plain wall")
assert(has_component(3, 1, "station_base"), "middle-ring break keeps plating beneath wall")
local girder = assert(t.structure_at(3, 1), "middle-ring wall break leaves a structure")
assert(girder.id == "girder", "middle-ring wall break leaves a girder")
assert(t.item_at(3, 1, "metal") ~= nil, "dismantled plain wall drops metal sheets")
assert(hit_at(dismantled, 4, 1), "wave penetrating broken wall reaches body behind it")

-- Lane 2 (y = 3): innermost-ring blast obliterates plain wall with no girder.
local obliterated = t.fire_blast({
    x = 2,
    y = 3,
    radius = 2,
    strength = 92,
    falloff = 10,
    cause = "wall_obliterate",
})
assert(obliterated.break_count > 0, "obliteration blast records structural breaks")
assert(not has_component(3, 3, "wall"), "strongest-ring blast removes plain wall")
assert(t.structure_at(3, 3) == nil, "obliterated plain wall leaves no girder behind")

-- Lane 3 (y = 5): reinforced wall survives and shields against a blast that
-- breaks a plain wall.
local rwall_hold = t.fire_blast({
    x = 2,
    y = 5,
    radius = 4,
    strength = 60,
    falloff = 10,
    cause = "rwall_shield",
})
assert(has_component(3, 5, "reinforced_wall"), "reinforced wall survives medium blast")
assert(not hit_at(rwall_hold, 4, 5), "reinforced wall absorbs medium wave completely")

-- Lane 4 (y = 7): heavier blast dismantles fresh reinforced wall into a
-- reinforced girder and penetrates behind it.
local rwall_break = t.fire_blast({
    x = 2,
    y = 7,
    radius = 4,
    strength = 92,
    falloff = 10,
    cause = "rwall_dismantle",
})
assert(not has_component(3, 7, "reinforced_wall"), "heavy blast removes reinforced wall")
local rgirder = assert(t.structure_at(3, 7), "dismantled reinforced wall leaves a structure")
assert(
    rgirder.id == "reinforced_girder",
    "dismantled reinforced wall leaves a reinforced girder"
)
assert(t.item_at(3, 7, "plasteel") ~= nil, "dismantled reinforced wall drops plasteel")
assert(hit_at(rwall_break, 4, 7), "wave penetrating reinforced wall reaches witness behind it")

-- ---------------------------------------------------------------------------
-- 2. WINDOW BREAKS BEFORE PLAIN WALL (LIVE FRAG GRENADE)
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "window before wall",
    environment: (kind: Exact(space), gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
        'R': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "reinforced_wall")])),
        'G': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "grille"), (component: "window_pane")])),
    },
    levels: [
        (
            rows: [
                "RRRRRRR",
                "R..G..R",
                "R.#...R",
                "R.....R",
                "R.....R",
                "RRRRRRR",
            ],
            structures: [
                (3, 4, "player_spawn"),
                (4, 2, "window", { "dir": "west" }),
            ],
            items: [(3, 2, "frag_grenade")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)
t.set_round_flag("lunatic/tfs:breathing", false)
local grenadier = t.join()
t.tick()

assert(t.target_at(grenadier, 4, 2, "window") ~= nil, "directional window stands before grenade")
assert(has_component(3, 1, "window_pane"), "full-tile window pane stands before grenade")
assert(has_component(2, 2, "wall"), "plain wall stands before grenade")

walk(grenadier, { "north", "north" })
t.click(grenadier, 3, 2, assert(t.target_at(grenadier, 3, 2, "frag_grenade")))
t.tick()
t.use_self(grenadier)
t.tick()
t.drop(grenadier)
t.tick()
walk(grenadier, { "south", "south" })

t.run_seconds(6)
local frag_summary = assert(t.blast_result(), "frag grenade fires through engine blast wave")
assert(frag_summary.reason == "frag_grenade", "frag blast summary records cause")
assert(frag_summary.break_count >= 2, "frag grenade shatters adjacent windows")
assert(t.target_at(grenadier, 4, 2, "window") == nil, "directional glass window shatters before plain wall")
assert(not has_component(3, 1, "window_pane"), "full-tile window pane shatters before plain wall")
assert(has_component(3, 1, "grille"), "underlying grille survives light window-shattering wave")
assert(has_component(2, 2, "wall"), "plain wall survives a compact frag grenade intact")

-- ---------------------------------------------------------------------------
-- 3. HULL BREACH VENTS PRESSURIZED ROOM TO VACUUM
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "hull breach vacuum vent",
    environment: (kind: Exact(space), gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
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
            structures: [(5, 2, "player_spawn")],
            painted: [
                (1, 1, "room_air"), (2, 1, "room_air"), (3, 1, "room_air"), (4, 1, "room_air"), (5, 1, "room_air"),
                (1, 2, "room_air"), (2, 2, "room_air"), (3, 2, "room_air"), (4, 2, "room_air"), (5, 2, "room_air"),
                (1, 3, "room_air"), (2, 3, "room_air"), (3, 3, "room_air"), (4, 3, "room_air"), (5, 3, "room_air"),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
    blends: {
        "room_air": (rows: [("n2", 32.9), ("o2", 8.7)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    0
)
t.set_round_flag("lunatic/tfs:breathing", false)
local _witness = t.join()
t.tick()

local before_kpa = t.room_pressure(5, 2) or 0
assert(before_kpa > 90, string.format("room starts pressurized, got %.1f kPa", before_kpa))

local breach = t.fire_blast({
    x = 2,
    y = 2,
    radius = 3,
    strength = 130,
    falloff = 15,
    cause = "hull_breach",
})
assert(breach.turf_change_count > 0, "hull breach commits batch turf changes")
local breached_tile = t.composition(2, 2)
assert(
    #breached_tile.components == 0 and breached_tile.resolved_substrate == "space",
    "devastating blast strips floor and plating down to bare space substrate"
)

t.run_seconds(4)
local after_kpa = t.room_pressure(5, 2) or 999
assert(
    after_kpa < 10,
    string.format("hull breach vents pressurized room to vacuum, got %.1f kPa", after_kpa)
)
