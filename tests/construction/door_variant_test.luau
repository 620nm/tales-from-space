-- A door variant, and the placement that contradicts it.
--
-- `airlock.engineering_glass` is not a second airlock: it is the one
-- airlock file with three properties defaulted -- the livery, the access
-- claim, and the window -- every one of which a map could already have
-- written on the placement itself (docs/MAP-PROPERTIES.md, the property
-- sheet). So the spec asks the two questions that make a variant worth having:
-- does it arrive already dressed, and does a placement still win?
--
-- Both are read off the LEAF's picture, which is the whole story in one
-- string: `door_eng_glass` is engineering's stripes with a window in
-- them, `door_eng` is the same stripes solid. A door that lost its
-- variant's livery, or one that ignored a placement saying `glass:
-- false`, spells a different word here.
--
-- tg's ladder this replaces: /obj/machinery/door/airlock/engineering
-- beside /glass beside /glass/engineering (airlock.dm) -- three objects
-- for two facts about one doorway.
t.world(
    [==[(
    name: "doorways",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#a...g#",
                "#.....#",
                "#######",
            ],
            structures: [
                (1, 2, "player_spawn"),
                (3, 1, "airlock.engineering_glass"),
                (3, 2, "airlock.engineering_glass", { "glass": false }),
                (5, 2, "airlock"),
                (4, 1, "airlock.interior_glass"),
                (4, 2, "airlock", { "paint": "interior" }),
                (1, 1, "apc"),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    7
)

local p = t.join()
t.tick()

-- It is a real prototype with a dotted id, placed like any other.
local glazed = t.structure_at(3, 1)
assert(glazed ~= nil, "the map stood a leaf there")
assert(glazed.id == "airlock.engineering_glass", "by its own id")
assert(
    glazed.sprite == "door_eng_glass",
    "and it arrived striped and glazed, from the variant's defaults: " .. tostring(glazed.sprite)
)

-- ...and a placement outranks the variant's ART. The prototype still carries
-- glass occupancy: crossing behavior and appearance are separate contracts.
-- Same variant, one property said otherwise, and only that property changes:
-- the stripes stay.
local solid = assert(t.structure_at(3, 2))
assert(solid.id == "airlock.engineering_glass", "the same variant")
assert(
    solid.sprite == "door_eng",
    "with the window taken out by the placement, and the livery kept: " .. tostring(solid.sprite)
)

-- The base entries are untouched by either of them. The solid interior base
-- at (4, 2) remains visible through the solid-looking glazed variant above,
-- explicitly pinning that occupancy comes from the prototype, not the art bit.
local plain = assert(t.structure_at(5, 2))
assert(
    t.target_at(p, 4, 2, "airlock") ~= nil,
    "the solid interior door stays visible through the solid-looking glazed variant"
)
assert(plain.id == "airlock", "the base is still the base")
assert(plain.sprite == "door", "in the station's own livery")

-- The interior leaf is a third LIVERY on the same file and nothing
-- else -- tg's /obj/machinery/door/airlock/public (airlock.dm:2274-
-- 2283), a whole sheet with its panes drawn the height of the door.
-- The glazed variant reads that sheet's own overlays, which is the
-- point of a livery carrying its two sets rather than the station's
-- glass being laid over anybody's frame.
local interior = assert(t.structure_at(4, 1))
assert(interior.id == "airlock.interior_glass", "the interior variant")
assert(
    interior.sprite == "door_int_glass",
    "arrives windowed, out of its own sheet: " .. tostring(interior.sprite)
)

-- ...and the same livery said on a placement, with no window in it,
-- is the solid interior leaf. One livery, two sets, one bit chooses.
local interior_solid = assert(t.structure_at(4, 2))
assert(interior_solid.id == "airlock", "the base with a livery written on it")
assert(
    interior_solid.sprite == "door_int",
    "is the same door solid: " .. tostring(interior_solid.sprite)
)
