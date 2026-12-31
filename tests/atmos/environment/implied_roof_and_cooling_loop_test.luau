-- Derived top-down exposure, top-plane roof caps, and unlimited ambient
-- boundaries:
--   1. On the top level of a map, exposure is sealed by the top-plane `roof:`
--      cap slab (`station_base` and `glass_floor` variants), even over bare
--      ground, `catwalk`, `lattice`, or an open stairwell tile; bare sky,
--      `catwalk`, and `lattice` in `roof:` stay exposed. `t.roof_composition`
--      and `t.set_roof_composition` read and mutate the roof cap without
--      disturbing the floor composition below.
--   2. When a level exists above a floor, `station_base` / `glass_floor` on
--      the lower level does NOT enclose it — a ceiling must be built on the
--      plane above, or sealed by the top-plane roof cap over an open stairwell.
--   3. An outdoor radiator cooling loop on a cold planet sheds heat into the
--      unlimited ambient atmosphere instead of heating the surrounding map,
--      foreign gas released outdoors is rapidly displaced, and an unroofed
--      multi-level space room vents rapidly to vacuum.
local conduit_matter = require("@helpers/conduit_matter")

local COLD_K = 259.15
local DISTRO = "l3"

-- ---------------------------------------------------------------------------
-- 1. TOP-PLANE ROOF CAP VS EXPOSED SKY
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "top plane roof cap",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(259.15)),
    legend: {
        ' ': (composition: ()),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'p': (composition: (components: [(component: "station_base")])),
        'f': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "catwalk_floor_iron")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
        '1': (composition: (substrate: Open, components: [(component: "glass_floor")])),
        '2': (composition: (substrate: Open, components: [(component: "reinforced_glass_floor")])),
        '3': (composition: (substrate: Open, components: [(component: "lead_glass_floor")])),
        '4': (composition: (substrate: Open, components: [(component: "reinforced_lead_glass_floor")])),
        'c': (composition: (components: [(component: "catwalk")])),
        'l': (composition: (components: [(component: "lattice")])),
    },
    levels: [
        (
            rows: [
                "            ",
                " ########## ",
                " #pfgr1234# ",
                " ########## ",
                "  clpfp1    ",
            ],
            structures: [(2, 2, "player_spawn")],
        ),
    ],
    roof: [
        "            ",
        " pppppppppp ",
        " ppfgr1234p ",
        " pppppppppp ",
        "  p1 cl   p ",
    ],
)]==],
    7,
    "free_build"
)

-- Open sky, catwalk, and lattice in `roof:` stay exposed even over station_base
-- or glass_floor decks; plating and glass_floor in `roof:` seal even over
-- catwalk, lattice, and bare ground.
assert(t.exposed(0, 0), "bare ground under open sky is exposed")
assert(not t.exposed(10, 4), "plating roof cap seals bare ground below")
assert(not t.exposed(2, 4), "plating roof cap seals catwalk below")
assert(not t.exposed(3, 4), "glass_floor roof cap seals lattice below")
assert(t.exposed(4, 4), "station_base on floor does not imply a roof under open sky")
assert(t.exposed(5, 4), "catwalk in roof cap does not seal exposure")
assert(t.exposed(6, 4), "lattice in roof cap does not seal exposure")
assert(t.exposed(7, 4), "glass_floor on floor does not imply a roof under open sky")

-- `t.roof_composition` reads the top-plane roof cap separately from the floor.
local catwalk_roof = assert(t.roof_composition(2, 4))
assert(#catwalk_roof.components == 1 and catwalk_roof.components[1].component == "station_base")
local lattice_roof = assert(t.roof_composition(3, 4))
assert(#lattice_roof.components == 1 and lattice_roof.components[1].component == "glass_floor")
assert(#assert(t.roof_composition(4, 4)).components == 0, "blank roof tile starts with no components")

-- `t.set_roof_composition` toggles exposure cleanly without disturbing the floor.
local floor_before = assert(t.composition(4, 4))
local floor_base = floor_before.components[1].instance
assert(t.set_roof_composition(4, 4, "plating"))
assert(not t.exposed(4, 4), "plating roof cap seals the top-level tile")
local plated_roof = assert(t.roof_composition(4, 4))
assert(#plated_roof.components == 1 and plated_roof.components[1].component == "station_base")

assert(t.set_roof_composition(4, 4, "glass_floor"))
assert(not t.exposed(4, 4), "glass_floor roof cap seals the top-level tile")
local glazed_roof = assert(t.roof_composition(4, 4))
assert(#glazed_roof.components == 1 and glazed_roof.components[1].component == "glass_floor")

assert(t.set_roof_composition(4, 4, "open"))
assert(t.exposed(4, 4), "opening the roof cap re-exposes the top-level tile")
local opened_roof = assert(t.roof_composition(4, 4))
assert(#opened_roof.components == 0 and opened_roof.substrate == "open")

local floor_after = assert(t.composition(4, 4))
assert(
    #floor_after.components == 1
        and floor_after.components[1].component == "station_base"
        and floor_after.components[1].instance == floor_base,
    "roof cap edits leave the floor composition below untouched"
)

-- Clearing and re-plating a roof cap over a catwalk preserves the catwalk.
local catwalk_id = assert(t.component_instance(2, 4, "catwalk"))
assert(t.set_roof_composition(2, 4, "bare"))
assert(t.exposed(2, 4), "clearing roof cap to bare re-exposes the catwalk")
assert(t.component_instance(2, 4, "catwalk") == catwalk_id, "clearing roof cap preserves floor catwalk")
assert(t.set_roof_composition(2, 4, "plating"))
assert(not t.exposed(2, 4), "re-plating roof cap re-seals the catwalk")
assert(t.component_instance(2, 4, "catwalk") == catwalk_id, "re-plating roof cap preserves floor catwalk")

-- Every station_base and glass_floor variant in `roof:` seals the room below.
for x = 2, 9 do
    assert(not t.exposed(x, 2), ("top-plane roof cap at (%d, 2) seals the room below"):format(x))
end

-- An injected foreign tracer inside the roofed room stays put, while
-- foreign gas dumped outdoors is rapidly displaced by the ambient sky.
local function indoor_co2(): number
    local sum = 0.0
    for x = 2, 9 do
        sum = sum + ((assert(t.room_gas(x, 2)).co2) or 0.0)
    end
    return sum
end

assert(t.foul_room(2, 2, "co2", 10.0))
assert(t.foul_room(0, 0, "co2", 10.0))
local indoor_before = indoor_co2()
local outdoor_before = (assert(t.room_gas(0, 0)).co2 or 0.0)
t.run_seconds(10)
local indoor_after = indoor_co2()
local outdoor_after = (assert(t.room_gas(0, 0)).co2 or 0.0)
assert(
    math.abs(indoor_after - indoor_before) < 1e-6,
    ("roof cap retains indoor tracer: %.4f -> %.4f"):format(indoor_before, indoor_after)
)
assert(
    outdoor_after < outdoor_before * 0.1,
    ("unlimited ambient sky rapidly displaces outdoor CO2: %.4f -> %.4f"):format(outdoor_before, outdoor_after)
)

-- ---------------------------------------------------------------------------
-- 2. MULTI-LEVEL: LOWER FLOOR DOES NOT IMPLY A ROOF UNTIL CEILING IS BUILT
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "multi-level requires ceiling",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(259.15)),
    legend: {
        ' ': (composition: ()),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '1': (composition: (substrate: Open, components: [(component: "glass_floor")])),
        'o': (composition: (substrate: Open)),
    },
    levels: [
        (
            rows: [
                "#####",
                "#..1#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn")],
        ),
        (
            rows: [
                "#####",
                "#ooo#",
                "#####",
            ],
            structures: [],
        ),
    ],
)]==],
    7,
    "free_build"
)

-- Even though level 0 has station_base and glass_floor, level 1 exists above
-- and is open, so level 0 is exposed to the sky.
for x = 1, 3 do
    assert(t.exposed(x, 1, 0), ("lower floor at (%d, 1, 0) stays exposed under open level 1"):format(x))
    assert(t.exposed(x, 1, 1), ("open level 1 tile at (%d, 1, 1) is exposed"):format(x))
end

-- Building ceilings on level 1 secures level 0 below them; removing one
-- re-exposes the column beneath it.
assert(t.set_composition(1, 1, "plating", 1))
assert(t.set_composition(2, 1, "glass_floor", 1))
assert(not t.exposed(1, 1, 0), "plating ceiling on level 1 secures level 0")
assert(not t.exposed(2, 1, 0), "glass floor ceiling on level 1 secures level 0")
assert(t.exposed(3, 1, 0), "unroofed neighbor column stays exposed")

assert(t.set_composition(1, 1, "open", 1))
assert(t.exposed(1, 1, 0), "opening the ceiling re-exposes level 0")

-- A top-plane roof cap over an open stairwell seals both the open upper tile
-- and the level beneath it; opening the cap re-exposes the whole column.
assert(t.set_roof_composition(3, 1, "plating"))
assert(not t.exposed(3, 1, 1), "plating roof cap seals open stairwell on level 1")
assert(not t.exposed(3, 1, 0), "plating roof cap over open stairwell seals level 0 below")
assert(t.set_roof_composition(3, 1, "glass_floor"))
assert(not t.exposed(3, 1, 1), "glass_floor roof cap seals open stairwell on level 1")
assert(not t.exposed(3, 1, 0), "glass_floor roof cap over open stairwell seals level 0 below")
assert(t.set_roof_composition(3, 1, "open"))
assert(t.exposed(3, 1, 1), "opening roof cap re-exposes open stairwell on level 1")
assert(t.exposed(3, 1, 0), "opening roof cap re-exposes level 0 below")

-- ---------------------------------------------------------------------------
-- 3. OUTDOOR COOLING LOOP SHEDS HEAT WITHOUT HEATING THE OUTSIDE MAP
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "outdoor radiator loop",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(259.15)),
    legend: {
        ' ': (composition: ()),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: [
                "             ",
                "             ",
                "             ",
                "             ",
                "             ",
                " ###         ",
                " #.#         ",
                " ###         ",
            ],
            structures: [(2, 6, "player_spawn")],
            conduits: [
                (x: 5, y: 2, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 7, y: 2, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 5, y: 3, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 6, y: 3, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
                (x: 7, y: 3, conduit: "pipe", channel: "l3", kind: "radiator_pipe", facing: 15),
            ],
        ),
    ],
    roof: [
        "             ",
        "             ",
        "             ",
        "             ",
        "             ",
        " ...         ",
        " ...         ",
        " ...         ",
    ],
)]==],
    7,
    "free_build"
)

assert(not t.exposed(2, 6), "roofed shed stays sheltered from outdoor sky")
assert(t.exposed(6, 2), "outdoor radiator yard stays open to sky")

-- Pump substantial heat into the outdoor radiator loop every second for 30 s.
local start_pipe_k = assert(conduit_matter.temperature(6, 2, DISTRO))
conduit_matter.heat(6, 2, 80000.0, DISTRO)
t.tick()
local heated_pipe_k = assert(conduit_matter.temperature(6, 2, DISTRO))
assert(heated_pipe_k > start_pipe_k + 200.0, "the radiator loop starts hot: " .. heated_pipe_k)

for _ = 1, 20 do
    conduit_matter.heat(6, 2, 15000.0, DISTRO)
    t.run_seconds(1)
end

-- After continuous heat rejection, the distant outside map remains cold and
-- close to ambient rather than heating up across the whole yard.
local far_k = assert(t.room_temperature(11, 2))
local edge_k = assert(t.room_temperature(1, 1))
assert(
    math.abs(far_k - COLD_K) < 2.0,
    ("distant outside stays near ambient %.2f K, got %.2f K"):format(COLD_K, far_k)
)
assert(
    math.abs(edge_k - COLD_K) < 2.0,
    ("edge outside stays near ambient %.2f K, got %.2f K"):format(COLD_K, edge_k)
)

-- Stop adding heat; the loop cools cleanly toward the cold sky.
local peak_pipe_k = assert(conduit_matter.temperature(6, 2, DISTRO))
t.run_seconds(60)
local cooled_pipe_k = assert(conduit_matter.temperature(6, 2, DISTRO))
assert(
    cooled_pipe_k < peak_pipe_k - 100.0,
    ("outdoor loop sheds heat: %.1f K -> %.1f K"):format(peak_pipe_k, cooled_pipe_k)
)

-- ---------------------------------------------------------------------------
-- 4. UNROOFED MULTI-LEVEL SPACE ROOM VENTS RAPIDLY TO VACUUM
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "unroofed space room",
    environment: (kind: Exact(space), gravity_m_s2: Exact(9.80665)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (substrate: Open)),
    },
    blends: {
        "room_air": (rows: [("o2", 8.6), ("n2", 32.4)], temperature_k: 293.15, amount: per_m3),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(2, 1, "player_spawn")],
            painted: [(1, 1, "room_air"), (2, 1, "room_air"), (3, 1, "room_air")],
        ),
        (
            rows: [
                "#####",
                "#ooo#",
                "#####",
            ],
            structures: [],
        ),
    ],
)]==],
    7,
    "space_station"
)

t.join()
t.tick()
assert(t.exposed(2, 1, 0), "lower space deck under open level 1 is exposed to vacuum")
assert(assert(t.room_pressure(2, 1, 0)) > 90.0, "painted air starts near one atmosphere")
t.run_seconds(5)
local vented_kpa = assert(t.room_pressure(2, 1, 0))
assert(
    vented_kpa < 5.0,
    ("open space ceiling rapidly evacuates the room: %.2f kPa left"):format(vented_kpa)
)
