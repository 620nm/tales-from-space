# Shuttle routes

How a mapper gives a [shuttle](SHUTTLES.md) its berths, its look and its way.

## Mapping a route

The pack chooses designs from [the manifest](../content/regions/manifest.ron).
Keep `regions.designs` and `regions.placements` out of the host source.
Under `regions.sites`, reserve two sites per service. Substitute
`a`, `b` or `c` for the final letter.

| Site | Purpose |
| --- | --- |
| `apron_a` | Lower berth. Its console keeps the trip |
| `terminal_a` | Upper berth |

Nothing is reserved above or between them. Each service flies on a map of its
own, `maps/ship_flight.ron`, which `content/lib/shuttles/ship_maps.luau`
installs under the sky of the berths' world
([Aloft](gamemodes/skies.md#aloft)). It gives the map up after the landing,
with the snow and litter on it, unless somebody stayed there. A ship without one waits at its berth with
its doors free, and the controls say so.

What people build onto a ship in flight becomes part of it, up to the rectangle
its flight site covers there, two levels high. So **each berth must hold the
whole rectangle of every ship it may take**, not only the tiles the hull covers.
A new hull needs a flight site of exactly its own size
(`HULLS` in `tools/maps/ship-flight.mjs`). A site larger than a berth would let
people build a ship that can never land.

A site may face any of the four ways: the ship and all aboard turn as it
lands. Reserve two levels for each hull, with a
support directly below the reference. Use disjoint footprints,
including the foundations. A wall that stands in the path stops no
ship on its timetable. The sites need not match: the surface pad
is solid ground, the terminal is open. Keep
fixed wiring, pipes, labels and furnishings outside the movable volume.
The engine's `docs/mapping/region-library.md` and
`docs/mapping/region-moves.md` describe admission.
One structure aboard that cannot turn keeps the ship from landing there, so
give every buildable one all four `facings` (`tools/test-roster-facts.mjs`).

Leave a surface pad as the plain ground around it, on both of its levels, so
people can walk onto it. An open cut there refuses every step. The ground one
level down is its support, and snow lies on it like on the rest of the field.
Lay the open terminal over grille and reinforced glass. A site's own cells take
no painted matter, so a pad opens bare and the first ten-second batch covers it. Light a hall with wall `light`s on a cable, as in the shuttle
yard, and open ground with `floodlight` masts.

The reference is the center tile of the bow, and the deck extends aft from
it. The directions below are for a site that faces north; turn them with any
other. Both passenger routes try the 9 × 13 liner first and the
7 × 11 courier second. Both sites must fit. The tanker needs 7 × 11.
The deck and ceiling are in the individual files under
[`content/regions/`](../content/regions/). The portable
[`cargo_box.region`](../designs/cargo_box.region) remains an independent
editor example.

Place one `berth_console` one tile east and one north of each endpoint
reference, in the state that names its site, such as `terminal_a`. Place an `airlock` painted
`public_glass` with `bolted` set one tile north of the reference on
passenger routes, or a
`stationary_tank` there for C. The console finds which way the berth faces
from that door or tank. The apron's console owns the trip, and the panel and
the other console refer to it. The panel, hatch and hold are found by their
cells in the ship's design (`content/lib/shuttles/berths.luau`): a new
passenger hull needs a row there. Power the gangway door from the north. The ship's hatch has its
own motor driving both halves together. A sealed, breathable concourse
with windows lets passengers watch with the doors shut.

## Roofs

From above a ship is its ceiling level, plus the engines and tanks no roof
covers. Each design has a titanium rim, a cockpit canopy at the bow and
louvers over the engines. The rest names the ship:

| Ship | Told by |
| --- | --- |
| Courier | one blue chevron pointing at the bow |
| Liner | three orange stripes and two rows of round skylights |
| Tanker | a narrow spine with two oil drops between open tank banks |

The markings are the `hull_*` decals (`content/compositions.luau`), drawn in
[hull_marks.aseprite](../assets/originals/art/shuttles/hull_marks.aseprite).
