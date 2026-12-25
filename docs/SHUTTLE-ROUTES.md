# Shuttle routes

How to give a map berths for the [shuttles](SHUTTLES.md), and how to change the
ships and their flight. Copy a berth from
[shuttle_yard.ron](../maps/shuttle_yard.ron) to start quickly: it has a pad, a
turned pad and two terminals.

## What a service needs

Each service needs **two berths on one map**: `apron_x` on the ground and
`terminal_x` above, where `x` is its letter. Leave a letter out and the map has
no such service. With only one of its two sites the map is refused, or has no ship.

| Letter | Ships it tries, in this order | Starts at |
| --- | --- | --- |
| `a` | liner 9 × 13, courier 7 × 11 | `terminal_a` |
| `b` | liner 9 × 13, courier 7 × 11 | `apron_b` |
| `c` | tanker 7 × 11 | `terminal_c` |

The first ship that fits **both** sites is used. The list is
[the manifest](../content/regions/manifest.ron), which also puts the ship on the
map: leave `regions.designs` and `regions.placements` out of the map file.

## Making a berth

### 1. The site

Add it under `regions.sites` in the map file:

```ron
"apron_a": (
    reference: (x: 10, y: 30, z: 0),
    facing: North,
    volume: [ /* every tile of the rectangle, on z 0 and on z 1 */ ],
    supports: [(x: 10, y: 30, z: -1)],
),
```

- `reference` is the ship's gate: the center tile of its bow. The hull extends
  aft from it.
- `facing` is where the bow points. Any of the four ways will do, and the two
  berths may differ: the ship turns as it lands, with everything aboard.
- `volume` is the whole rectangle of the largest ship that may come, on two
  levels: its deck and its roof.
- `supports` is the tile below the reference. It must be able to carry weight.

No two sites may share a tile, supports included. Keep the map's own cables,
pipes, labels and furniture out of the volume.

### 2. The ground

**A pad on the ground** is the plain ground of the field around it, on both
levels: `(composition: ())`. People can then walk onto it, and snow lies on it. An open cut there
would refuse every step. Paint no blend on the tiles of a site: they take none.
In a snowy world a pad starts bare and collects snow from the first fall.

**A terminal in the air** is open on both levels (`substrate: Open`). Put grille
and reinforced glass one level below it to carry the ship.

### 3. The gate

The bow touches the hall. Seen with the bow north, `R` being the reference:

```text
   hall    G =      generator, and a cable from it to the tile before the door
           . D C    gate door on the tile north of R, console to its east
   ship      R
```

- **Door** (services A and B): an `airlock` with `"paint": "public_glass"` and
  `"bolted": true`. It takes its power from the cable on the hall side. The
  ship's hatch has a motor of its own.
- **Tank** (service C): a `stationary_tank` in place of the door.
- **Console**: a `berth_console` whose state is the name of the site, such as
  `apron_a`. Never place two with the same state.

Turn the picture with the site: the console is always on the ship's starboard
side. It finds the way the ship lies from the door or tank beside it, so any
other place leaves the controls offline. Only consoles that come with the map
start a service, not one placed during a round.

### 4. Around it

- Seal the hall and give it air. Light it with wall `light`s on a cable, and
  open ground with `floodlight` masts.
- A ship on its timetable flies through whatever stands in the way, other ships
  included. Place the pads so that their ways do not cross. Only
  [the yard's tool](#the-yards-tool) checks that, and only for the yard.
- A pilot can fly only where the whole ship is over the map, so leave some ground
  around the pads.

### 5. Tanks for service C

The supply is a tank of `crude_oil` at `apron_c`. For a supply that never ends,
set `unlimited` on it and give its blend as a `total`. For a refinery that never
fills, set `unlimited` on the tank at `terminal_c` and give it an empty blend.
Other tanks run dry or fill up.

### 6. Trying it

Load the map as a new round in Free Build. A or C comes down by itself, and B
waits for its console. If the controls say they are offline, look at the place
and the state of both consoles. If they go on saying that there is no flight path
yet, the world has no [sky aloft](#the-flight-map-and-its-sky).

## How far a ship may grow

People can [build onto a ship in flight](SHUTTLES.md#building-onto-a-ship). A
grown ship fills its whole rectangle, so **every berth must hold the rectangle**
and not only the outline of the hull. The limit is the ship's site on the flight
map, which is exactly as large as the ship (`HULLS` in
`tools/maps/ship-flight.mjs`). Were it larger than a berth, people could build a
ship that can never land.

A structure that cannot turn keeps a ship from a berth that faces another way.
So every structure whose side matters needs all four `facings`
(`tools/test-roster-facts.mjs` checks the roster).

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

## The yard's tool

`shuttle_yard.ron` is written by `tools/maps/shuttle-yard.mjs`. Change that
file and run it with node; it overwrites an editor save. It refuses pads whose
ships could meet in the air (`tools/maps/flight-lanes.mjs`).

## Changing or adding a ship

The ships are drawn in [content/regions/](../content/regions/), one file each, with
the bow north. The scripts find things by their place in that drawing
(`content/lib/shuttles/berths.luau`):

| What | Where |
| --- | --- |
| `shuttle_hatch`, or the tanker's `shuttle_hold` | the gate: first row, center column |
| `flight_panel` | three rows aft of the gate, one column to port |
| a generator, and an outlet in reach of the panel | anywhere aboard; only the helm needs them |

A new ship also needs:

- a row in `HULLS` in `berths.luau`, and a place in `PASSENGER` or `OIL`;
- its name in the candidates of the manifest;
- a flight site: a row in `HULLS` in `tools/maps/ship-flight.mjs`, then run it;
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
| Liner | three orange stripes and two rows of round skylights |
| Tanker | a narrow spine with two oil drops between open tank banks |

The markings are the `hull_*` decals (`content/compositions.luau`), drawn in
[hull_marks.aseprite](../assets/originals/art/shuttles/hull_marks.aseprite).
