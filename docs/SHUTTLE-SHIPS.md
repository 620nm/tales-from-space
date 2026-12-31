# The ships themselves

How the [shuttles](SHUTTLES.md) are drawn, how they fly, and what a new ship
needs. To put berths on a map, [shuttle routes](SHUTTLE-ROUTES.md) is enough.

## Spare passenger ships

Open either `.region` file in the editor to change its deck or roof. Each has a
powered flight panel, cabin air and a harness at every seat. Both face north
with their reference and only contact at the bow hatch.

| Design | Berth on both levels | Seating | Placement key | Initial site |
| --- | --- | --- | --- | --- |
| [Spare arrival courier](../designs/arrival_spare.region) | 7 × 11 | 8 seats facing a three-tile aisle | `arrivals` | `terminal_a` |
| [Spare departure liner](../designs/departure_spare.region) | 9 × 13 | 18 seats with three aisles and room to cross at each end | `departures` | `apron_b` |

To fly a spare on one map, prepare [both berths](SHUTTLE-ROUTES.md#making-a-berth)
for its service. Choose **Map → Embed design file**, then **Map → Inspect regions**.

- For an empty site, **Bind** the design at the initial site above. In the
  saved map's `regions.placements`, rename the generated key (such as
  `placement_1`) to the service's placement key. Reopen the map and validate it.
- If the map already has that placement, use **Replace** on its site to keep
  the key.

An explicit placement overrides the manifest for that service. The map keeps
its own copy of the ship. To pick up later edits, select the embedded design
and use **Refresh from file**.

## Changing or adding a ship

The default ships are drawn in [content/regions/](../content/regions/), one file
each, with the bow north. The scripts find things by their place in that drawing
(`content/lib/shuttles/berths.luau`):

| What | Where |
| --- | --- |
| `shuttle_hatch`, or the tanker's `shuttle_hold` | the gate: first row, center column |
| `flight_panel` | three rows aft of the gate, one column to port |
| a generator, and an outlet in reach of the panel | anywhere aboard; only the helm needs them |

A new ship also needs:

- a row in `HULLS` in `berths.luau`, and a place in `PASSENGER` or `OIL`;
- named ship room areas (`tagged_areas` for helm, cabins and engineering using
  `lunatic/tfs:area.*.name` keys, `kind: "ship"` and `fields: {"hull": "<name>"}`)
  plus the `ship_<name>` tag on its panel's tile (`content/area_tags.luau`), or
  the scripts do not recognize it; all ship areas travel automatically across
  takeoff, flight, rotation and landing;
- its name in the candidates of the manifest;
- if it is larger than 9 × 13, a larger `HULL` in `tools/maps/ship-flight.mjs`, then
  run it;
- for a new size, a landing outline and countdown in
  `content/visual_effects.luau` and blasts in `content/wind_sources.luau`;
- its name in `crush.SHIPS`, in the list of `warning.MESSAGES` in
  `content/fixtures/shuttle/berth_console.luau`, and the lines for both in
  `locale/`.

## Roofs

From above a ship is its upper level, and the engines and tanks no roof covers.
Every roof has a titanium rim, a canopy at the bow and louvers over the engines.
The rest tells the ships apart:

| Ship | Told by |
| --- | --- |
| Courier | one blue chevron pointing at the bow |
| Spare courier | two blue stripes flanking a single row of skylights |
| Liner | three orange stripes and two rows of round skylights |
| Spare liner | two orange bands across the ship, with the skylights between them |
| Tanker | a narrow spine with two oil drops between open tank banks |

Roof plates (`titanium_white`, `hull_plate`) shed snow (`sheds_fallout`), so the
markings stay in sight; engines and tanks collect it.

The markings are the `hull_*` decals (`content/compositions.luau`), drawn in
[hull_marks.aseprite](../assets/originals/art/shuttles/hull_marks.aseprite).

## The flight map and its sky

A ship flies on a map of its own, laid over the map of its berths.
`content/lib/shuttles/ship_maps.luau` makes one for each service, from
`maps/ship_flight.ron`, and gives it up after the landing with the snow and litter
on it. It keeps one that somebody has stayed on. A ship without a flight map
waits at its berth with its doors unlocked.

The map has the sky of the world below: the `aloft` variant of its environment
([Aloft](gamemodes/skies.md#aloft)). A new world needs one, or no ship can leave.

## The paths

[motions.ron](../content/regions/motions.ron) has three paths. All are measured
from the berth and turn with it.

| Path | What it does | Seconds |
| --- | --- | --- |
| `takeoff` | Straight up, then away over the bow | 5 |
| `landing` | In over the stern, then straight down | 10 |
| `hover` | One rise and fall over a berth that refuses the ship | 3 |

The seconds are in `content/lib/shuttles/timings.luau`, and
`content/lib/shuttles/course.luau` flies the paths.

A flight takes the same time whatever the distance, so the picture of the ship
jumps once: from the end of `takeoff`, 8 levels above one berth, to the start of
`landing`, 8 levels above the other. **No jump may start or end below level 8 of
the map**, because the people aboard would see it in the ground below. That ground
has to be out of sight at level 8 and still in sight at level 6, the highest a
pilot can go. If you change the first frame of `landing`, change
`LANDING_ASTERN` and `LANDING_LEVELS` in `course.luau` too. The shuttle specs
check every flight for jumps (`bench.smooth`).

What people below see of a ship is in `levels.exterior` in
`content/capabilities.luau`: only a shadow high up, a hull that fades in from 4.5
levels above them and is solid from 3.
